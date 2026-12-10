"""v2.8.1 — forensic propagation of 403 envelope on SDMXForbiddenError.

Mirrors the SDMXNotFoundError envelope-propagation pattern (#D9 / issue #100,
v2.7-era). The motivation here is the v9 Arm B HOLD on v2.8.0
``cascade_on_empty``: 28 FIRE_ALREADY_WORKING cells where the cascade walked
into a 403-gated dataflow and the wrapper could not distinguish a Cloudflare
edge 403 from a genuine SDMX entitlement 403. The previous one-line
``raise SDMXForbiddenError(error_msg)`` threw away the headers that
disambiguate the two cases.

Back-compat contract verified by these tests:
  - ``str(err)`` and ``err.args[0]`` remain the positional message.
  - ``except SDMXForbiddenError:`` clauses (test_fallback_fix.py,
    test_download.py) keep catching the new instance.

Pattern borrowed from ``test_sdmx_not_found_fields.py``.
"""

import re

import pytest
import requests
import responses

from unicefdata.sdmx_client import (
    SDMXError,
    SDMXForbiddenError,
    UNICEFSDMXClient,
)

SDMX_ANY = re.compile(r"https://sdmx\.data\.unicef\.org/.*")


def test_default_construction_is_backward_compatible():
    """Positional message + bare construction must still work."""
    err = SDMXForbiddenError("boom")
    assert str(err) == "boom"
    assert err.args[0] == "boom"
    assert err.response_text is None
    assert err.response_headers == {}
    assert err.status_code is None
    assert err.last_url is None
    assert isinstance(err, SDMXError)  # base preserved


def test_structured_fields_set_via_kwargs():
    """All four kwargs round-trip onto the instance."""
    err = SDMXForbiddenError(
        "m",
        response_text="<html>blocked</html>",
        response_headers={"CF-Ray": "abc123", "Server": "cloudflare"},
        status_code=403,
        last_url="https://sdmx.data.unicef.org/ws/public/sdmxapi/rest/data/UNICEF,FOO",
    )
    assert err.response_text == "<html>blocked</html>"
    assert err.response_headers == {"CF-Ray": "abc123", "Server": "cloudflare"}
    assert err.status_code == 403
    assert err.last_url.endswith("UNICEF,FOO")


def test_response_headers_defensively_copied():
    """Mutating the caller's header dict must not bleed into the exception."""
    src = {"CF-Ray": "abc123"}
    err = SDMXForbiddenError("m", response_headers=src)
    src["X-Sneaky"] = "added-after"
    assert err.response_headers == {"CF-Ray": "abc123"}


def test_existing_except_clause_still_catches():
    """test_fallback_fix.py / test_download.py both use bare `except
    SDMXForbiddenError:` — that catch must still match an instance built with
    the new kwargs.
    """
    caught = False
    try:
        raise SDMXForbiddenError(
            "Access Denied (403)",
            response_text="forbidden",
            response_headers={"Server": "cloudflare"},
            status_code=403,
            last_url="https://sdmx.data.unicef.org/foo",
        )
    except SDMXForbiddenError:
        caught = True
    assert caught


@responses.activate
def test_handle_http_error_propagates_403_envelope():
    """End-to-end: _handle_http_error on a real 403 response populates all
    four structured attributes.
    """
    url = "https://sdmx.data.unicef.org/ws/public/sdmxapi/rest/data/UNICEF,FOO,1.0/all"
    responses.add(
        responses.GET,
        url,
        body="<html><body>Access blocked by Cloudflare</body></html>",
        status=403,
        headers={
            "CF-Ray": "8a1b2c3d4e5f-FRA",
            "Server": "cloudflare",
            "X-Request-Id": "req-12345",
        },
    )

    client = UNICEFSDMXClient()
    # _handle_http_error reads getattr(self, '_last_url', None); set it so we
    # can assert it survives propagation.
    client._last_url = url

    try:
        resp = requests.get(url)
        resp.raise_for_status()
    except requests.exceptions.HTTPError as http_err:
        with pytest.raises(SDMXForbiddenError) as exc:
            client._handle_http_error(http_err, "FOO", attempt=0, max_retries=3)

    err = exc.value
    # Message back-compat
    assert "Access Denied (403)" in str(err)
    assert "FOO" in str(err)
    # Structured envelope
    assert err.status_code == 403
    assert err.last_url == url
    assert "Cloudflare" in (err.response_text or "")
    assert err.response_headers.get("CF-Ray") == "8a1b2c3d4e5f-FRA"
    assert err.response_headers.get("Server") == "cloudflare"
    assert err.response_headers.get("X-Request-Id") == "req-12345"


@responses.activate
def test_handle_http_error_403_truncates_response_text_to_500_chars():
    """`response_text` is sliced to 500 chars inside ``_handle_http_error``;
    SDMXForbiddenError must receive the already-truncated string.
    """
    url = "https://sdmx.data.unicef.org/ws/public/sdmxapi/rest/data/UNICEF,BAR,1.0/all"
    huge_body = "X" * 5000
    responses.add(responses.GET, url, body=huge_body, status=403)

    client = UNICEFSDMXClient()
    client._last_url = url

    try:
        resp = requests.get(url)
        resp.raise_for_status()
    except requests.exceptions.HTTPError as http_err:
        with pytest.raises(SDMXForbiddenError) as exc:
            client._handle_http_error(http_err, "BAR", attempt=0, max_retries=3)

    err = exc.value
    assert err.response_text is not None
    assert len(err.response_text) == 500
    assert err.response_text == "X" * 500
