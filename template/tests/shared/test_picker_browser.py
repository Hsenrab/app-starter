import shutil
import subprocess
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlsplit

import pytest
from django.conf import settings
from django.template.loader import render_to_string
from django.test import RequestFactory

from shared.ui.views import pick_list_context

pytestmark = pytest.mark.area_pages


def test_picker_ignores_out_of_order_responses():
    browser = next(
        (
            path
            for name in ("chromium", "chromium-browser", "google-chrome")
            if (path := shutil.which(name))
        ),
        None,
    )
    if not browser:
        pytest.skip("Chromium is not installed")

    class Handler(BaseHTTPRequestHandler):
        def do_GET(self):
            path = urlsplit(self.path)
            if path.path == "/wait":
                time.sleep(2.5)
                content = b""
            elif path.path in ("/htmx.js", "/pick-list.js"):
                name = (
                    "htmx-2.0.8.min.js" if path.path == "/htmx.js" else "pick-list.js"
                )
                content = (
                    settings.BASE_DIR / "shared/static/shared" / name
                ).read_bytes()
            elif path.path == "/dev/patterns/":
                params = parse_qs(path.query)
                if (
                    params.get("q") in (["Choice 02"], ["Choice 0"])
                    and not params.get("theme")
                    and not params.get("chosen")
                ):
                    time.sleep(0.6)
                request = RequestFactory().get(self.path)
                content = render_to_string(
                    "shared/patterns/pick_results.html", pick_list_context(request)
                ).encode()
            else:
                context = pick_list_context(RequestFactory().get("/"))
                form = render_to_string("shared/patterns/pick_list.html", context)
                content = f"""<!doctype html><html><head>
<style>.pick-list__choices {{ height: 40px; overflow: auto }}</style>
<script src="/htmx.js"></script><script src="/pick-list.js"></script></head>
<body>{form}<output id="result">pending</output><img src="/wait">
<script>
document.addEventListener("DOMContentLoaded", () => {{
  const search = document.querySelector('[name=q]');
  function filter(value) {{
    search.value = value;
    search.dispatchEvent(new Event("input", {{bubbles: true}}));
  }}
  const theme = document.querySelector('[name=theme]');
  setTimeout(() => filter("Choice 02"), 100);
  setTimeout(() => {{
    theme.value = "Creative";
    theme.dispatchEvent(new Event("change", {{bubbles: true}}));
  }}, 150);
  setTimeout(() => {{
    const results = document.querySelector("#picker-results");
    const url = new URL(location.href);
    if (!results.textContent.includes("Showing 1 of 30") ||
        !results.textContent.includes("Creative") || url.searchParams.get("q") !== "Choice 02" ||
        url.searchParams.get("theme") !== "Creative") {{
      document.querySelector("#result").textContent = "stale filter";
      return;
    }}
    theme.value = "";
    theme.dispatchEvent(new Event("change", {{bubbles: true}}));
    filter("Choice 0");
    setTimeout(() => {{
      const choices = document.querySelector(".pick-list__choices");
      choices.scrollTop = 20;
      window.expectedScroll = choices.scrollTop;
      const input = choices.querySelector('[value="2"]');
      input.focus({{preventScroll: true}});
      input.click();
    }}, 50);
    setTimeout(() => {{
      const results = document.querySelector("#picker-results");
      const choices = results.querySelector(".pick-list__choices");
      const input = choices.querySelector('[value="2"]');
      const url = new URL(location.href);
      document.querySelector("#result").textContent =
        results.textContent.includes("Showing 9 of 30") && input && input.checked &&
        document.activeElement === input && window.expectedScroll > 0 &&
        choices.scrollTop === window.expectedScroll &&
        url.searchParams.get("q") === "Choice 0" && url.searchParams.get("chosen") === "2"
          ? "passed" : "stale selection";
    }}, 800);
  }}, 850);
}});
</script></body></html>""".encode()
            self.send_response(200)
            self.end_headers()
            try:
                self.wfile.write(content)
            except BrokenPipeError:
                pass

        def log_message(self, format, *args):
            pass

    server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    try:
        result = subprocess.run(
            [
                browser,
                "--headless",
                "--no-sandbox",
                "--disable-gpu",
                "--disable-dev-shm-usage",
                "--dump-dom",
                f"http://127.0.0.1:{server.server_port}/",
            ],
            capture_output=True,
            text=True,
            timeout=20,
            check=True,
        )
        assert '<output id="result">passed</output>' in result.stdout, result.stdout
    finally:
        server.shutdown()
        server.server_close()
        thread.join()
