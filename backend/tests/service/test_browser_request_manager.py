import threading
import time
from http.server import BaseHTTPRequestHandler, HTTPServer

import gevent
import pytest
import requests
from requests_hardened.ip_filter import InvalidIPAddress
from requests_hardened.ip_filter import filter_host as real_filter_host

from app.service import browser_request_manager
from app.service.browser_request_manager import BrowserRequestManager


class _Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        self.server.hits.append((self.path, self.headers.get("Host")))
        self.server.cookies.append(self.headers.get("Cookie"))
        time.sleep(self.server.delay)
        if self.server.redirect_to:
            self.send_response(302)
            self.send_header("Location", self.server.redirect_to)
            if self.server.set_cookie:
                self.send_header("Set-Cookie", self.server.set_cookie)
            self.send_header("Content-Length", "0")
            self.end_headers()
            return
        body = b"<html><title>ok</title></html>"
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


def _start_server(redirect_to=None, set_cookie=None, delay=0.0):
    server = HTTPServer(("127.0.0.1", 0), _Handler)
    server.hits = []
    server.cookies = []
    server.redirect_to = redirect_to
    server.set_cookie = set_cookie
    server.delay = delay
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server


@pytest.fixture
def servers():
    started = []

    def start(redirect_to=None, set_cookie=None, delay=0.0):
        server = _start_server(redirect_to, set_cookie, delay)
        started.append(server)
        return server

    yield start
    for server in started:
        server.shutdown()
        server.server_close()


def test_rejects_internal_addresses(servers):
    internal = servers()
    url = f"http://127.0.0.1:{internal.server_address[1]}/"

    with pytest.raises(InvalidIPAddress):
        BrowserRequestManager().send_request("GET", url)

    assert internal.hits == []


def test_rejects_redirect_to_internal_address(servers, monkeypatch):
    """
    A public page must not be able to redirect the backend to an internal
    service: every redirect hop is checked by the IP filter again.
    """
    internal = servers()
    internal_port = internal.server_address[1]
    public = servers(redirect_to=f"http://localhost:{internal_port}/api/recipe/1")
    public_port = public.server_address[1]

    def filter_host(hostname, port, *, allow_loopback):
        # The loopback server stands in for a public address
        if port == public_port:
            return "127.0.0.1"
        return real_filter_host(hostname, port, allow_loopback=allow_loopback)

    monkeypatch.setattr(browser_request_manager, "filter_host", filter_host)

    with pytest.raises(InvalidIPAddress):
        BrowserRequestManager().send_request(
            "GET", f"http://127.0.0.1:{public_port}/recipe"
        )

    assert len(public.hits) == 1
    assert internal.hits == []


def test_connects_to_the_checked_address(servers, monkeypatch):
    """
    The connection is pinned to the address the IP filter checked, so a
    second DNS lookup (DNS rebinding) cannot redirect it.
    """
    server = servers()
    port = server.server_address[1]
    checked = []

    def filter_host(hostname, port, *, allow_loopback):
        checked.append((hostname, port))
        return "127.0.0.1"

    monkeypatch.setattr(browser_request_manager, "filter_host", filter_host)

    # .invalid never resolves (RFC 2606): the request only succeeds through
    # the pinned address
    res = BrowserRequestManager().send_request(
        "GET", f"http://rebind.invalid:{port}/recipe"
    )

    assert res.status_code == 200
    assert checked == [("rebind.invalid", port)]
    assert server.hits == [("/recipe", f"rebind.invalid:{port}")]


def test_follows_public_redirects(servers, monkeypatch):
    target = servers()
    target_port = target.server_address[1]
    start = servers(redirect_to=f"http://target.invalid:{target_port}/final")
    monkeypatch.setattr(
        browser_request_manager,
        "filter_host",
        lambda hostname, port, *, allow_loopback: "127.0.0.1",
    )

    res = BrowserRequestManager().send_request(
        "GET", f"http://start.invalid:{start.server_address[1]}/"
    )

    assert res.status_code == 200
    assert target.hits == [("/final", f"target.invalid:{target_port}")]


def test_stops_redirect_loops(servers, monkeypatch):
    loop = servers()
    loop.redirect_to = f"http://127.0.0.1:{loop.server_address[1]}/again"
    monkeypatch.setattr(
        browser_request_manager,
        "filter_host",
        lambda hostname, port, *, allow_loopback: "127.0.0.1",
    )

    with pytest.raises(requests.TooManyRedirects):
        BrowserRequestManager(max_redirects=3).send_request("GET", loop.redirect_to)

    assert len(loop.hits) == 4


def _allow_all(monkeypatch):
    monkeypatch.setattr(
        browser_request_manager,
        "filter_host",
        lambda hostname, port, *, allow_loopback: "127.0.0.1",
    )


def test_keeps_cookies_across_redirects(servers, monkeypatch):
    """
    A cookie set on a redirect is sent to the redirect target, but not to the
    next request of the manager.
    """
    target = servers()
    target_port = target.server_address[1]
    start = servers(
        redirect_to=f"http://shop.invalid:{target_port}/final",
        set_cookie="session=abc; Path=/",
    )
    _allow_all(monkeypatch)
    manager = BrowserRequestManager()

    manager.send_request("GET", f"http://shop.invalid:{start.server_address[1]}/")
    manager.send_request("GET", f"http://shop.invalid:{target_port}/again")

    assert start.cookies == [None]
    assert target.cookies == ["session=abc", None]


def test_ignores_proxies_from_the_environment(servers, monkeypatch):
    """
    A proxy resolves the hostname on its own and would bypass the pinned
    address, so the proxy variables of the environment are ignored.
    """
    proxy = servers()
    target = servers()
    proxy_url = f"http://127.0.0.1:{proxy.server_address[1]}"
    for name in ("http_proxy", "HTTP_PROXY", "https_proxy", "HTTPS_PROXY", "all_proxy"):
        monkeypatch.setenv(name, proxy_url)
    monkeypatch.delenv("no_proxy", raising=False)
    monkeypatch.delenv("NO_PROXY", raising=False)
    _allow_all(monkeypatch)

    res = BrowserRequestManager().send_request(
        "GET", f"http://target.invalid:{target.server_address[1]}/recipe"
    )

    assert res.status_code == 200
    assert proxy.hits == []
    assert len(target.hits) == 1


def test_does_not_block_other_greenlets(servers, monkeypatch):
    """
    The backend runs gevent workers: a slow recipe fetch must not stall the
    other greenlets of the worker.
    """
    slow = servers(delay=0.5)
    _allow_all(monkeypatch)
    ticks = []

    def ticker():
        for _ in range(20):
            ticks.append(time.monotonic())
            gevent.sleep(0.02)

    greenlet = gevent.spawn(ticker)
    BrowserRequestManager().send_request(
        "GET", f"http://slow.invalid:{slow.server_address[1]}/"
    )
    ticks_during_fetch = len(ticks)
    greenlet.kill()

    assert ticks_during_fetch >= 10


@pytest.mark.parametrize(
    "url", ["file:///etc/passwd", "gopher://example.com/", "ftp://example.com/"]
)
def test_rejects_other_schemes(url):
    with pytest.raises(requests.exceptions.InvalidSchema):
        BrowserRequestManager().send_request("GET", url)
