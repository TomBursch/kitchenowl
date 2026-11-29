"""
HTTP client for fetching recipe pages that presents the TLS and HTTP/2
fingerprint of a real browser.

Bot protections such as Cloudflare reject python-requests based on its TLS
fingerprint, regardless of the User-Agent header. curl_cffi impersonates a
browser on the TLS level, so these sites serve the page.

The SSRF protection of requests_hardened is kept: every hop (including each
redirect target) is resolved and checked with the IP filter of
requests_hardened, and the connection is pinned to the checked IP address so
a second DNS lookup cannot point it to an internal address (DNS rebinding).
Proxies from the environment are ignored: a proxy resolves the hostname on its
own, which would bypass the pinned address.
"""

from http.cookiejar import CookieJar
from urllib.parse import urljoin, urlsplit

import requests
from curl_cffi import CurlOpt
from curl_cffi import requests as curl_requests
from curl_cffi.requests import BrowserTypeLiteral, Response
from curl_cffi.requests.session import HttpMethod, ThreadType
from requests_hardened.ip_filter import filter_host

REDIRECT_CODES = (301, 302, 303, 307, 308)
DEFAULT_PORTS = {"http": 80, "https": 443}


class BrowserRequestManager:
    def __init__(
        self,
        impersonate: BrowserTypeLiteral = "chrome",
        timeout: tuple[float, float] = (2, 10),
        max_redirects: int = 10,
        allow_loopback: bool = False,
        thread: ThreadType | None = "gevent",
    ):
        self._impersonate: BrowserTypeLiteral = impersonate
        self._timeout = timeout
        self._max_redirects = max_redirects
        self._allow_loopback = allow_loopback
        # The backend runs gevent workers: libcurl blocks the worker unless the
        # transfer runs in the native thread pool of gevent
        self._thread: ThreadType | None = thread

    def send_request(self, method: HttpMethod, url: str) -> Response:
        # Cookies set during the redirects of this request, not shared between
        # requests. The jar keeps domain, path and Secure restrictions.
        cookies = CookieJar()
        for _ in range(self._max_redirects + 1):
            res = self._send_pinned(method, url, cookies)
            location = res.headers.get("location")
            if res.status_code not in REDIRECT_CODES or not location:
                return res
            url = urljoin(url, location)
            if res.status_code == 303:
                method = "GET"
        raise requests.TooManyRedirects(f"Exceeded {self._max_redirects} redirects")

    def _send_pinned(
        self, method: HttpMethod, url: str, cookies: CookieJar
    ) -> Response:
        parts = urlsplit(url)
        if parts.scheme not in DEFAULT_PORTS:
            raise requests.exceptions.InvalidSchema(f"Unsupported scheme: {url}")
        hostname = parts.hostname
        if not hostname:
            raise requests.exceptions.InvalidURL(f"Invalid URL: {url}")
        port = parts.port or DEFAULT_PORTS[parts.scheme]

        # Raises InvalidIPAddress for private, loopback and reserved addresses
        ip = filter_host(hostname, port, allow_loopback=self._allow_loopback)

        # A fresh session per hop, so neither the connection pool nor the DNS
        # cache of an earlier request can bypass the pinned address.
        try:
            with curl_requests.Session(
                thread=self._thread,
                trust_env=False,
                cookies=cookies,
                curl_options={
                    CurlOpt.RESOLVE: [f"{hostname}:{port}:{ip}"],
                    CurlOpt.PROTOCOLS_STR: "http,https",
                    CurlOpt.REDIR_PROTOCOLS_STR: "http,https",
                },
            ) as session:
                return session.request(
                    method,
                    url,
                    impersonate=self._impersonate,
                    timeout=self._timeout,
                    allow_redirects=False,
                )
        except curl_requests.RequestsError as e:
            # Callers handle the exceptions of requests, as with requests_hardened
            raise requests.ConnectionError(str(e)) from e
