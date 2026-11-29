import threading
from http.server import BaseHTTPRequestHandler, HTTPServer

import pytest
import requests
from requests_hardened.ip_filter import InvalidIPAddress
from requests_hardened.ip_filter import filter_host as real_filter_host

from app.service import browser_request_manager
from app.service.browser_request_manager import BrowserRequestManager


class _Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        self.server.hits.append((self.path, self.headers.get("Host")))
        if self.server.redirect_to:
            self.send_response(302)
            self.send_header("Location", self.server.redirect_to)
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


def _start_server(redirect_to=None):
    server = HTTPServer(("127.0.0.1", 0), _Handler)
    server.hits = []
    server.redirect_to = redirect_to
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server


@pytest.fixture
def servers():
    started = []

    def start(redirect_to=None):
        server = _start_server(redirect_to)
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


@pytest.mark.parametrize(
    "url", ["file:///etc/passwd", "gopher://example.com/", "ftp://example.com/"]
)
def test_rejects_other_schemes(url):
    with pytest.raises(requests.exceptions.InvalidSchema):
        BrowserRequestManager().send_request("GET", url)
