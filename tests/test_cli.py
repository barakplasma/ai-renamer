import base64
from collections import Counter
from contextlib import contextmanager
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
import re
from pathlib import Path
import shutil
import signal
import struct
import subprocess
import sys
import tempfile
import threading
import time
import unittest

ROOT = Path(__file__).resolve().parents[1]
BINARY = ROOT / ".build/ai-renamer"
PNG = base64.b64decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jR14AAAAASUVORK5CYII="
)

def tiff_ifd(entries, start):
    """One big-endian TIFF directory at START, its long values right after it."""
    head = len(entries) * 12 + 6
    table, data = b"", b""
    for tag, kind, count, value in sorted(entries):
        if len(value) <= 4:
            table += struct.pack(">HHI", tag, kind, count) + value.ljust(4, b"\0")
        else:
            table += struct.pack(">HHI", tag, kind, count) + struct.pack(">I", start + head + len(data))
            data += value + b"\0" * (len(value) % 2)
    return struct.pack(">H", len(entries)) + table + b"\0\0\0\0" + data


def exif_jpeg(place=True):
    """A JPEG start and an EXIF block: taken May 1 2024 with an iPhone 15, in Tel Aviv."""
    def text(tag, value):
        raw = value.encode() + b"\0"
        return (tag, 2, len(raw), raw)

    def degrees(d, m, s100):
        return struct.pack(">6I", d, 1, m, 1, s100, 100)

    gps = [text(1, "N"), (2, 5, 3, degrees(32, 5, 708)), text(3, "E"), (4, 5, 3, degrees(34, 46, 5448))]
    exif = [text(0x9003, "2024:05:01 14:30:00")]
    first = [text(0x010F, "Apple"), text(0x0110, "iPhone 15")]
    size = len(tiff_ifd(first + [(0x8769, 4, 1, b"\0" * 4)] + ([(0x8825, 4, 1, b"\0" * 4)] if place else []), 8))
    exif_at = 8 + size
    exif_ifd = tiff_ifd(exif, exif_at)
    gps_at = exif_at + len(exif_ifd)
    pointers = [(0x8769, 4, 1, struct.pack(">I", exif_at))] + ([(0x8825, 4, 1, struct.pack(">I", gps_at))] if place else [])
    tiff = b"MM\0*" + struct.pack(">I", 8) + tiff_ifd(first + pointers, 8) + exif_ifd + (tiff_ifd(gps, gps_at) if place else b"")
    app1 = b"Exif\0\0" + tiff
    return b"\xff\xd8\xff\xe1" + struct.pack(">H", len(app1) + 2) + app1 + b"\xff\xd9"


def fake_converter(folder, name, output=b"\xff\xd8converted\xff\xd9"):
    """A program on PATH that notes its arguments and prints OUTPUT."""
    script = folder / name
    folder.mkdir(exist_ok=True)
    script.write_text("#!/bin/sh\n"
                      f'printf "%s\\n" "$@" > "{folder}/{name}.args"\n'
                      "printf '" + "".join(f"\\{b:03o}" for b in output) + "'\n")
    script.chmod(0o755)
    return folder


class ModelServer(ThreadingHTTPServer):
    request_queue_size = 128


@contextmanager
def model(answer="Quarterly Report", delay=0, *, model_id="lm-vision", usage=None, models=None):
    requests = []
    hits = Counter()
    active = peak = 0
    lock = threading.Lock()

    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def send(self, body, status=200):
            self.send_response(status)
            self.send_header("Content-Type", "application/json")
            self.end_headers()
            try:
                self.wfile.write(json.dumps(body).encode())
            except (BrokenPipeError, ConnectionResetError):
                pass

        def do_GET(self):
            hits[self.path] += 1
            if self.path == "/api/tags":
                self.send({"models": [{"name": "mistral"}, {"name": "llava:latest"}]})
            elif self.path.endswith("/models"):
                self.send({"data": [{"id": name} for name in (models or [model_id])]})
            else:
                self.send({}, 404)

        def do_POST(self):
            nonlocal active, peak
            body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
            with lock:
                requests.append((self.path, self.headers.get("Authorization"), body))
                active += 1
                peak = max(peak, active)
            try:
                time.sleep(delay)
                if isinstance(answer, list):
                    with lock:
                        reply = answer[min(len(requests), len(answer)) - 1]
                else:
                    reply = answer
                if reply is None:
                    self.send({"error": {"message": "Model unavailable"}}, 503)
                elif self.path == "/api/generate":
                    extra = {"prompt_eval_count": usage[0], "eval_count": usage[1]} if usage else {}
                    self.send({"response": reply, **extra})
                else:
                    extra = ({"usage": {"prompt_tokens": usage[0], "completion_tokens": usage[1]}}
                             if usage else {})
                    self.send({"choices": [{"message": {"content": reply}}], **extra})
            finally:
                with lock:
                    active -= 1

    with ModelServer(("127.0.0.1", 0), Handler) as server:
        server_thread = threading.Thread(target=server.serve_forever, daemon=True)
        server_thread.start()
        try:
            yield f"http://127.0.0.1:{server.server_port}", requests, hits, lambda: peak
        finally:
            server.shutdown()
            server_thread.join()


@contextmanager
def docling(status="success", text="# Quarterly accounts", http_status=200):
    uploads = []

    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def do_POST(self):
            from email import policy
            from email.parser import BytesParser

            raw = self.rfile.read(int(self.headers["Content-Length"]))
            header = f"Content-Type: {self.headers['Content-Type']}\r\n\r\n".encode()
            message = BytesParser(policy=policy.default).parsebytes(header + raw)
            fields = {
                part.get_param("name", header="content-disposition"):
                    (part.get_filename(), part.get_payload(decode=True))
                for part in message.iter_parts()
            }
            uploads.append((self.path, self.headers.get("X-Api-Key"), fields))
            self.send_response(http_status)
            self.send_header("Content-Type", "application/json")
            self.end_headers()
            self.wfile.write(json.dumps({"status": status, "document": {"md_content": text}}).encode())

    with ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server:
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            yield f"http://127.0.0.1:{server.server_port}", uploads
        finally:
            server.shutdown()
            thread.join(timeout=5)


@contextmanager
def catalog(prices):
    hits = []

    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def do_GET(self):
            hits.append(self.path)
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.end_headers()
            self.wfile.write(json.dumps(prices).encode())

    with ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server:
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            yield f"http://127.0.0.1:{server.server_port}/api.json", hits
        finally:
            server.shutdown()
            thread.join(timeout=5)


PRICES = {
    "alibaba": {"id": "alibaba", "models": {
        "qwen4-35b-a3b": {"id": "qwen4-35b-a3b", "cost": {"input": 0.2, "output": 1.0}},
        "free-model": {"id": "free-model"},
    }},
    "other": {"models": {"solo-model": {"cost": {"input": 3, "output": 15}}}},
}


@contextmanager
def batch_server():
    """A provider with a batch API: files go up, a batch is made, answers come back as JSONL or inline."""
    seen = {"uploads": [], "batches": [], "live": [], "keys": []}
    lock = threading.Lock()

    def answer(custom_id):
        return {"choices": [{"message": {"content": f"Batch {custom_id}"}}],
                "usage": {"prompt_tokens": 10, "completion_tokens": 2}}

    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def send(self, body, status=200, raw=None):
            self.send_response(status)
            self.send_header("Content-Type", "application/json")
            self.end_headers()
            self.wfile.write(raw if raw is not None else json.dumps(body).encode())

        def do_GET(self):
            with lock:
                lines = [line for upload in seen["uploads"] for line in upload]
                inline = [r for batch in seen["batches"] for r in batch.get("requests", [])]
            if self.path.endswith("/batches/batch_1"):
                self.send({"id": "batch_1", "status": "completed", "output_file_id": "file-out", "error_file_id": None,
                           "request_counts": {"total": len(lines), "completed": len(lines), "failed": 0}})
            elif self.path.endswith("/files/file-out/content"):
                out = "".join(json.dumps({"custom_id": line["custom_id"],
                                          "response": {"status_code": 200, "body": answer(line["custom_id"])}}) + "\n"
                              for line in lines)
                self.send(None, raw=out.encode())
            elif self.path == "/api/v1/batches/or-1":
                results = [{"id": f"res-{i}", "custom_id": r["custom_id"],
                            "response": {"status_code": 200, "body": answer(r["custom_id"])}, "error": None}
                           for i, r in enumerate(inline)]
                self.send({"id": "or-1", "status": "completed", "results": list(reversed(results))})
            else:
                self.send({}, 404)

        def do_POST(self):
            raw = self.rfile.read(int(self.headers["Content-Length"]))
            with lock:
                seen["keys"].append(self.headers.get("Authorization"))
            if self.path.endswith("/files"):
                lines = [json.loads(line) for line in raw.split(b"\n") if line.startswith(b'{"custom_id"')]
                with lock:
                    seen["uploads"].append(lines)
                self.send({"id": "file-in", "object": "file", "purpose": "batch"})
            elif self.path.endswith("/batches"):
                body = json.loads(raw)
                with lock:
                    seen["batches"].append(body)
                if "requests" in body:
                    self.send({"id": "or-1", "status": "validating"}, 202)
                else:
                    self.send({"id": "batch_1", "status": "validating"})
            elif self.path.endswith("/chat/completions"):
                with lock:
                    seen["live"].append(json.loads(raw))
                self.send({"choices": [{"message": {"content": "Live Name"}}]})
            else:
                self.send({}, 404)

    with ModelServer(("127.0.0.1", 0), Handler) as server:
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            yield f"http://127.0.0.1:{server.server_port}", seen
        finally:
            server.shutdown()
            thread.join()


class Renamer(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.home = self.root / "home"
        self.home.mkdir()
        self.files = self.root / "files"
        self.files.mkdir()
        self.env = {**os.environ, "HOME": str(self.home),
                    "XDG_STATE_HOME": str(self.root / "state")}

        for name in ("DOCLING_SERVE_URL", "DOCLING_SERVE_API_KEY", "OPENAI_API_KEY", "OPENROUTER_API_KEY",
                     "GEMINI_API_KEY", "GOOGLE_API_KEY", "DOUBLEWORD_API_KEY"):
            self.env.pop(name, None)

    def run_cli(self, *args, ok=True):
        result = subprocess.run([BINARY, *args, "+RTS", "--threads", "2", "-RTS"],
                                env=self.env, capture_output=True, text=True, timeout=40)
        self.assertEqual(result.returncode, 0 if ok else 1, result.stdout + result.stderr)
        return result.stdout + result.stderr

    def test_recursive_progress_collision_and_config(self):
        sub = self.files / "sub"
        sub.mkdir()
        (sub / "loop").symlink_to(self.files, target_is_directory=True)
        (self.files / "original.TXT").write_text("root text")
        (sub / "other.txt").write_text("nested text")
        (self.files / "quarterly_report.txt").write_text("existing content")
        (sub / "skip.bin").write_bytes(b"binary")
        (sub / ".DS_Store").touch()
        with model() as (url, requests, hits, _):
            output = self.run_cli(self.files, f"--base-url={url}", "-s", "true",
                                  "--case", "snakeCase", "--custom-prompt=Ignore dates")
            self.assertIn("100% || 4/4 Files || ETA: 0s", output)
            self.assertIn("Processing directory: sub", output)
            self.assertIn("Unsupported file: sub/skip.bin", output)
            self.assertEqual(hits["/api/tags"], 1)
            self.assertTrue(all(body["model"] == "llava:latest" and
                                "Ignore dates" in body["prompt"] for _, _, body in requests))
            self.assertEqual((self.files / "quarterly_report.txt").read_text(), "existing content")
            self.assertEqual((self.files / "quarterly_report1.txt").read_text(), "root text")
            self.assertEqual((sub / "quarterly_report.txt").read_text(), "nested text")
            # The taken name is asked about twice more before a number is added.
            self.assertEqual(len(requests), 5)
            (self.files / "new.txt").write_text("new")
            self.run_cli(self.files / "new.txt")
            self.assertEqual((self.files / "quarterly_report2.txt").read_text(), "new")
            self.assertEqual(len(requests), 8)

    def test_concurrent_requests_and_unique_names(self):
        for index in range(64):
            (self.files / f"input-{index:02}.txt").write_text(str(index))
        with model("Parallel Result", delay=0.25) as (url, calls, _, peak):
            output = self.run_cli(self.files, "-u", url, "-m", "mock", "--jobs=32")
        self.assertGreaterEqual(peak(), 12)
        # Every file but the first to finish finds the name taken and asks
        # again, up to three asks in all.
        self.assertTrue(64 <= len(calls) <= 192, len(calls))
        self.assertIn("100% || 64/64 Files", output)
        self.assertEqual(len(list(self.files.glob("parallel-result*.txt"))), 64)
        self.assertEqual({f.read_text() for f in self.files.iterdir()}, {str(i) for i in range(64)})
        print(f"Concurrency test peak: {peak()} simultaneous model requests")

    def test_openai_image_and_lm_studio_discovery(self):
        source = self.files / "img.PNG"
        source.write_bytes(PNG)
        with model("Simple Image") as (url, calls, hits, _):
            self.run_cli(source, "-p", "openai", "-u", url + "/v1", "-a", "test-key")
            path, authorization, body = calls[-1]
            self.assertEqual(path, "/v1/chat/completions")
            self.assertEqual(authorization, "Bearer test-key")
            self.assertEqual(body["model"], "gpt-4o")
            self.assertEqual(body["messages"][0]["content"][1]["image_url"]["url"],
                             "data:image/png;base64," + base64.b64encode(PNG).decode())
            self.assertEqual((self.files / "simple-image.png").read_bytes(), PNG)
            self.run_cli(self.files / "simple-image.png", "-p", "lm-studio")
            self.assertEqual(hits["/v1/models"], 1)
            self.assertEqual(calls[-1][2]["model"], "lm-vision")

    def test_local_provider_discovers_model_and_keeps_settings_separate(self):
        first = self.files / "first.txt"
        first.write_text("Quarterly spreadsheet plan")
        saved = self.home / "ai-renamer.json"
        saved.write_text(json.dumps({
            "defaultProvider": "openai",
            "defaultModel": "cloud-model",
            "defaultBaseURL": "https://api.openai.com",
            "defaultApiKey": "cloud-test-key",
        }))
        with model("first renamed<|eot_id|>", model_id="system") as (url, requests, hits, _):
            self.run_cli(first, "--provider=local", "--base-url=" + url + "/v1/")
            self.assertEqual(hits["/v1/models"], 1)
            path, auth, body = requests[0]
            self.assertEqual((path, auth, body["model"]), ("/v1/chat/completions", None, "system"))
            self.assertIn("Quarterly spreadsheet plan", body["messages"][0]["content"])
            self.assertIsInstance(body["messages"][0]["content"], str)
            first = self.files / "first-renamed.txt"
            self.run_cli(first, "--model=custom-local", "--api-key=local-test-key")
            self.assertEqual(requests[1][1], "Bearer local-test-key")
            self.assertEqual(requests[1][2]["model"], "custom-local")
        with model("new endpoint", model_id="llama-file") as (url, requests, hits, _):
            self.run_cli(first, "--base-url=" + url)
            self.assertEqual(hits["/v1/models"], 1)
            self.assertEqual(requests[0][2]["model"], "llama-file")
            self.assertIsNone(requests[0][1])
        self.assertEqual(json.loads(saved.read_text())["defaultApiKey"], "cloud-test-key")


    def test_openrouter_preset_reads_its_key_and_picks_the_newest_flash(self):
        note = self.files / "note.txt"
        note.write_text("Quarterly spreadsheet plan")
        self.env["OPENROUTER_API_KEY"] = "router-key"
        listed = ["meta-llama/llama-4", "google/gemini-2.5-flash", "google/gemini-3-flash",
                  "google/gemini-3-flash-preview", "google/gemini-2.5-flash-lite"]
        with model("router answer", models=listed) as (url, requests, hits, _):
            self.run_cli(note, "--provider=openrouter", "--base-url=" + url + "/api")
            self.assertEqual(hits["/api/v1/models"], 1)
            path, auth, body = requests[0]
            self.assertEqual((path, auth, body["model"]),
                             ("/api/v1/chat/completions", "Bearer router-key", "google/gemini-3-flash"))
        self.assertTrue((self.files / "router-answer.txt").exists())
        self.assertNotIn("router-key", (self.home / "ai-renamer.json").read_text())

    def test_google_preset_keeps_its_versioned_path(self):
        note = self.files / "note.txt"
        note.write_text("Quarterly spreadsheet plan")
        self.env["GOOGLE_API_KEY"] = "google-key"
        listed = ["models/gemini-2.5-flash", "models/gemini-3.1-flash", "models/gemini-3.1-pro"]
        with model("google answer", models=listed) as (url, requests, hits, _):
            self.run_cli(note, "--provider=google", "--base-url=" + url + "/v1beta/openai")
            self.assertEqual(hits["/v1beta/openai/models"], 1)
            path, auth, body = requests[0]
            self.assertEqual((path, auth, body["model"]),
                             ("/v1beta/openai/chat/completions", "Bearer google-key", "gemini-3.1-flash"))

    def test_doubleword_preset_and_a_given_key_wins(self):
        note = self.files / "note.txt"
        note.write_text("Quarterly spreadsheet plan")
        self.env["DOUBLEWORD_API_KEY"] = "env-key"
        with model("doubleword answer") as (url, requests, _, _):
            self.run_cli(note, "--provider=doubleword", "--base-url=" + url + "/v1", "--model=Qwen/Qwen3-VL-30B",
                         "--api-key=given-key")
            path, auth, body = requests[0]
            self.assertEqual((path, auth, body["model"]), ("/v1/chat/completions", "Bearer given-key", "Qwen/Qwen3-VL-30B"))

    def test_unknown_provider_lists_the_presets(self):
        note = self.files / "note.txt"
        note.write_text("text")
        output = self.run_cli(note, "--provider=nope", ok=False)
        self.assertIn("ollama, lm-studio, openai, openrouter, google, doubleword, local", output)

    @unittest.skipUnless(shutil.which("ffmpeg") and shutil.which("ffprobe"), "ffmpeg is unavailable")
    def test_short_video_sends_frames_and_cleans_up(self):
        source = self.files / "clip.mp4"
        subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi", "-i", "color=s=32x32:d=0.5",
                        "-pix_fmt", "yuv420p", str(source)], check=True, timeout=15)
        self.env["TMPDIR"] = str(self.root)
        with model("Sample Video") as (url, calls, _, _):
            self.run_cli(source, "-u", url, "-m", "vision")
            body = calls[0][2]
        self.assertEqual(len(body["images"]), 1)
        self.assertIn("Analyze these 1 frames", body["prompt"])
        self.assertTrue((self.files / "sample-video.mp4").is_file())
        self.assertEqual(list(self.root.glob("ai-renamer-*")), [])

    @unittest.skipUnless(shutil.which("pdftotext"), "pdftotext is unavailable")
    def test_pdf_is_sent_as_extracted_text(self):
        source = self.files / "document.pdf"
        stream = b"BT /F1 16 Tf 20 55 Td (Quarterly accounts) Tj ET"
        objects = [
            b"<< /Type /Catalog /Pages 2 0 R >>",
            b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
            b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 240 100] "
            b"/Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>",
            b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
            b"<< /Length %d >>\nstream\n" % len(stream) + stream + b"\nendstream",
        ]
        pdf = b"%PDF-1.4\n"
        offsets = []
        for number, body in enumerate(objects, 1):
            offsets.append(len(pdf))
            pdf += b"%d 0 obj\n" % number + body + b"\nendobj\n"
        xref = len(pdf)
        pdf += b"xref\n0 6\n0000000000 65535 f \n"
        pdf += b"".join(b"%010d 00000 n \n" % offset for offset in offsets)
        pdf += b"trailer\n<< /Size 6 /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % xref
        source.write_bytes(pdf)
        with model("Annual Accounts") as (url, calls, _, _):
            self.run_cli(source, "-u", url, "-m", "mock")
        self.assertIn("Quarterly accounts", calls[0][2]["prompt"])
        self.assertEqual((self.files / "annual-accounts.pdf").read_bytes(), pdf)

    def test_docling_upload_supplies_extracted_text_to_model_and_rollback(self):
        original = self.files / "2025 accounts.DOCX"
        original.write_bytes(b"opaque office bytes")
        with docling() as (docling_url, uploads), model("New Name") as (url, calls, _, _):
            self.env.update(DOCLING_SERVE_URL=docling_url + "/v1/", DOCLING_SERVE_API_KEY="local-test")
            output = self.run_cli(original, "-u", url, "-m", "mock")
        path, key, fields = uploads[0]
        self.assertEqual((path, key), ("/v1/convert/file", "local-test"))
        self.assertEqual(fields["files"], ("2025 accounts.DOCX", b"opaque office bytes"))
        self.assertEqual(fields["to_formats"][1], b"md")
        self.assertIn("# Quarterly accounts", calls[0][2]["prompt"])
        self.assertNotIn("opaque office bytes", calls[0][2]["prompt"])
        self.assertTrue((self.files / "new-name.docx").is_file())
        run = re.search(r"Run ID: (\S+)", output).group(1)
        self.assertIn("restored 1 file(s)", self.run_cli("--rollback", run))
        self.assertEqual(original.read_bytes(), b"opaque office bytes")

    def test_docling_failures_leave_documents_untouched(self):
        for status, http_status in (("failure", 200), ("failure", 503)):
            with self.subTest(http_status=http_status):
                original = self.files / f"incoming-{http_status}.pdf"
                original.write_bytes(b"PDF fixture")
                with docling(status, "partial content", http_status) as (docling_url, uploads), \
                     model() as (url, calls, _, _):
                    self.env["DOCLING_SERVE_URL"] = docling_url
                    output = self.run_cli(original, "--base-url=" + url, "-m", "mock", ok=False)
                self.assertIn("Docling", output)
                self.assertEqual(len(uploads), 1)
                self.assertEqual(len(calls), 0)
                self.assertEqual(original.read_bytes(), b"PDF fixture")


    def test_empty_directory_reaches_completion(self):
        output = self.run_cli(self.files, "-m", "mock")
        self.assertIn("100% || 0/0 Files || ETA: 0s", output)


    def test_failed_model_leaves_source_intact(self):
        original = self.files / "source.txt"
        original.write_text("Keep this")
        with model(None) as (url, _, _, _):
            output = self.run_cli(original, "-m", "mock", "-u", url, ok=False)
        self.assertIn("Model unavailable", output)
        self.assertIn("1/1 Files", output)
        self.assertEqual(original.read_text(), "Keep this")

    def test_rollback_restores_all_original_names_and_is_repeatable(self):
        expected = {"one.TXT": b"one", "two.txt": b"two"}
        for filename, text in expected.items():
            (self.files / filename).write_bytes(text)
        with model("Same Name") as (url, _, _, _):
            output = self.run_cli(self.files, "-u", url, "-m", "mock")
        run = re.search(r"Run ID: (\S+)", output).group(1)
        self.assertEqual(self.run_cli("--list-runs").strip(), run)
        self.assertIn("restored 2 file(s)", self.run_cli("--rollback", run))
        self.assertIn("restored 0 file(s)", self.run_cli("--rollback", run))
        self.assertEqual({p.name: p.read_bytes() for p in self.files.iterdir()}, expected)

    def test_rename_and_rollback_keep_the_same_file_and_bytes(self):
        original = self.files / "source.txt"
        content = b"Quarterly sales\n" * 100
        original.write_bytes(content)
        before = original.stat()

        with model("Quarterly Report") as (url, _, _, _):
            output = self.run_cli(original, "-u", url, "-m", "mock")
        run = re.search(r"Run ID: (\S+)", output).group(1)
        renamed = self.files / "quarterly-report.txt"
        self.assertFalse(original.exists())
        after = renamed.stat()
        self.assertEqual((after.st_dev, after.st_ino, after.st_size),
                         (before.st_dev, before.st_ino, before.st_size))
        self.assertEqual(renamed.read_bytes(), content)

        self.assertIn("restored 1 file(s)", self.run_cli("--rollback", run))
        self.assertFalse(renamed.exists())
        restored = original.stat()
        self.assertEqual((restored.st_dev, restored.st_ino, restored.st_size),
                         (before.st_dev, before.st_ino, before.st_size))
        self.assertEqual(original.read_bytes(), content)

    def test_rollback_conflicts_preserve_both_files(self):
        original = self.files / "original.txt"
        original.write_text("original")
        with model("new name") as (url, _, _, _):
            output = self.run_cli(original, "-u", url, "-m", "mock")
        run = re.search(r"Run ID: (\S+)", output).group(1)
        renamed = self.files / "new-name.txt"
        original.write_text("unrelated replacement")
        self.assertIn("occupied", self.run_cli("--rollback", run, ok=False))
        self.assertEqual(original.read_text(), "unrelated replacement")
        self.assertEqual(renamed.read_text(), "original")
        original.unlink()
        before = renamed.stat()
        renamed.write_text("modified")
        os.utime(renamed, ns=(before.st_atime_ns, before.st_mtime_ns))
        self.assertEqual(renamed.stat().st_size, before.st_size)
        self.assertIn("changed", self.run_cli("--rollback", run, ok=False))
        self.assertEqual(renamed.read_text(), "modified")
        self.assertFalse(original.exists())

    def test_rollback_removes_new_name_after_interrupted_link_move(self):
        original = self.files / "original.txt"
        original.write_text("original")
        inode = original.stat().st_ino
        with model("new name") as (url, _, _, _):
            output = self.run_cli(original, "-u", url, "-m", "mock")
        run = re.search(r"Run ID: (\S+)", output).group(1)
        renamed = self.files / "new-name.txt"
        # Re-create the disk state after link() and before unlink().
        os.link(renamed, original)
        self.assertIn("restored 1 file(s)", self.run_cli("--rollback", run))
        self.assertEqual(list(self.files.iterdir()), [original])
        self.assertEqual(original.stat().st_ino, inode)
        self.assertEqual(original.read_text(), "original")
        self.assertIn("restored 0 file(s)", self.run_cli("--rollback", run))

    def test_rollback_keeps_both_names_when_original_is_an_identical_copy(self):
        original = self.files / "original.txt"
        original.write_text("original")
        with model("new name") as (url, _, _, _):
            output = self.run_cli(original, "-u", url, "-m", "mock")
        run = re.search(r"Run ID: (\S+)", output).group(1)
        renamed = self.files / "new-name.txt"
        shutil.copy2(renamed, original)
        self.run_cli("--rollback", run, ok=False)
        self.assertEqual(original.read_text(), "original")
        self.assertEqual(renamed.read_text(), "original")

    def test_failed_journal_prevents_renames(self):
        bad_state = Path(self.env["XDG_STATE_HOME"])
        bad_state.write_text("this is a file")
        original = self.files / "original.txt"
        original.write_text("untouched")
        with model() as (url, calls, _, _):
            output = self.run_cli(original, "-u", url, "-m", "mock", ok=False)
        self.assertIn("Cannot start the recovery journal", output)
        self.assertEqual(calls, [])
        self.assertEqual(original.read_text(), "untouched")

    def test_killed_run_is_recoverable_and_active_run_is_locked(self):
        expected = {"first.txt": "first", "second.txt": "second"}
        for filename, content in expected.items():
            (self.files / filename).write_text(content)
        moved = self.files / "new-name.txt"
        with model("new name", delay=1.5) as (url, _, _, _):
            process = subprocess.Popen(
                [BINARY, self.files, "-u", url, "-m", "mock", "-j", "1",
                 "+RTS", "--threads", "2", "-RTS"],
                env=self.env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
            try:
                deadline = time.monotonic() + 10
                while not moved.exists() and process.poll() is None and time.monotonic() < deadline:
                    time.sleep(0.025)
                self.assertTrue(moved.exists())
                run = self.run_cli("--list-runs").strip()
                self.assertIn("still active", self.run_cli("--rollback", run, ok=False))
            finally:
                process.kill()
                process.communicate(timeout=5)
        self.assertIn("restored 1 file(s)", self.run_cli("--rollback", run))
        self.assertEqual({p.name: p.read_text() for p in self.files.iterdir()}, expected)
        self.assertFalse(moved.exists())

    def test_rollback_ignores_an_incomplete_journal_tail(self):
        original = self.files / "original.txt"
        original.write_text("untouched")
        with model("new name") as (url, _, _, _):
            output = self.run_cli(original, "-u", url, "-m", "mock")
        run = re.search(r"Run ID: (\S+)", output).group(1)
        # Re-create the disk state between a synced intent and its rename.
        (self.files / "new-name.txt").rename(original)
        journal = Path(self.env["XDG_STATE_HOME"]) / "ai-renamer" / (run + ".journal")
        with journal.open("ab") as stream:
            stream.write(b"incomplete journal write")
        self.assertIn("restored 0 file(s)", self.run_cli("--rollback", run))
        self.assertEqual(original.read_text(), "untouched")

    def test_source_replaced_during_inference_is_left_alone(self):
        original = self.files / "original.txt"
        original.write_text("before")
        with model("New Name", delay=1) as (url, calls, _, _):
            process = subprocess.Popen(
                [BINARY, original, "-u", url, "-m", "mock", "+RTS", "--threads", "2", "-RTS"],
                env=self.env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
            try:
                deadline = time.monotonic() + 5
                while not calls and time.monotonic() < deadline:
                    time.sleep(0.02)
                self.assertTrue(calls)
                old = self.root / "old.txt"
                original.rename(old)
                original.write_text("replacement")
                stdout, stderr = process.communicate(timeout=5)
                self.assertEqual(process.returncode, 1, stdout + stderr)
                self.assertIn("source changed", stdout + stderr)
                self.assertEqual(old.read_text(), "before")
            finally:
                if process.poll() is None:
                    process.kill()
                    process.communicate(timeout=5)
        self.assertEqual(original.read_text(), "replacement")
        self.assertFalse((self.files / "new-name.txt").exists())

    def test_pattern_picks_files_by_glob_and_is_not_saved(self):
        photos = self.files / "photos" / "2026"
        photos.mkdir(parents=True)
        (photos / "trip.TXT").write_text("trip")
        (self.files / "photos" / "top.txt").write_text("top")
        (self.files / "notes.md").write_text("notes")
        (self.files / "skip.txt").write_text("skip")
        with model() as (url, calls, _, _):
            output = self.run_cli(self.files, "-u", url, "-m", "mock", "-s", "true",
                                  "--pattern", "photos/**/*.txt", "-g", "*.{md,markdown}")
        self.assertIn("Pattern: photos/**/*.txt, *.{md,markdown}", output)
        self.assertIn("100% || 3/3 Files", output)
        self.assertEqual(len(calls), 3)
        self.assertTrue((self.files / "skip.txt").exists())
        self.assertTrue((self.files / "quarterly-report.md").exists())
        self.assertTrue((photos / "quarterly-report.txt").exists())
        self.assertTrue((self.files / "photos" / "quarterly-report.txt").exists())
        saved = json.loads((self.home / "ai-renamer.json").read_text())
        self.assertNotIn("pattern", json.dumps(saved))

    def test_pattern_regular_expression_and_invalid_one(self):
        (self.files / "IMG_0001.txt").write_text("one")
        (self.files / "img_x.txt").write_text("two")
        (self.files / "other.txt").write_text("three")
        with model() as (url, calls, _, _):
            output = self.run_cli(self.files, "-u", url, "-m", "mock", "-g", r"/^img_\d+\./i")
            self.assertIn("100% || 1/1 Files", output)
            self.assertEqual(len(calls), 1)
            self.assertTrue((self.files / "img_x.txt").exists())
            self.assertTrue((self.files / "other.txt").exists())
            output = self.run_cli(self.files, "-u", url, "-m", "mock", "-g", "/(unclosed/", ok=False)
            self.assertIn("is not a valid regular expression", output)
            self.assertEqual(len(calls), 1)

    def test_pattern_that_matches_nothing_renames_nothing(self):
        (self.files / "a.txt").write_text("a")
        with model() as (url, calls, _, _):
            output = self.run_cli(self.files, "-u", url, "-m", "mock", "-g", "*.pdf")
        self.assertIn("100% || 0/0 Files", output)
        self.assertEqual(calls, [])
        self.assertTrue((self.files / "a.txt").exists())

    def test_template_fills_fields_from_the_answer_and_is_not_saved(self):
        (self.files / "scan.txt").write_text("receipt")
        answer = '<think>{"maybe"}</think>{"date": "2024-03-09", "company": "Blue Bottle", "amount": null}'
        with model(answer) as (url, calls, _, _):
            output = self.run_cli(self.files, "-u", url, "-m", "mock",
                                  "--template", "{date}_{Company}_{amount}", "--date-format", "DD.MM.YY")
        self.assertIn("Template: {date}_{Company}_{amount}", output)
        self.assertTrue((self.files / "09.03.24_blue-bottle.txt").exists(), output)
        prompt = calls[0][2]["prompt"]
        self.assertIn("- company: the company or organization", prompt)
        self.assertIn("Respond with a JSON object only", prompt)
        saved = json.loads((self.home / "ai-renamer.json").read_text())
        self.assertNotIn("template", json.dumps(saved).lower())

    def test_template_reads_an_answer_in_lines_and_own_fields(self):
        (self.files / "a.txt").write_text("a")
        with model("**Title**: Coffee receipt\nInvoice total: 18.58") as (url, calls, _, _):
            self.run_cli(self.files, "-u", url, "-m", "mock", "-t", "{title} ({invoice-total})")
        self.assertTrue((self.files / "coffee-receipt (18.58).txt").exists(), list(self.files.iterdir()))
        self.assertIn("- invoice-total: the invoice total", calls[0][2]["prompt"])

    def test_template_of_file_fields_needs_no_model(self):
        note = self.files / "notes.txt"
        note.write_text("n")
        os.utime(note, (1709985600, 1709985600))
        with model() as (url, calls, _, _):
            output = self.run_cli(self.files, "-u", url, "-m", "mock", "-t", "{modified}_{original}")
        self.assertEqual(calls, [])
        self.assertTrue((self.files / "2024-03-09_notes.txt").exists(), output)

    def test_bad_template_or_date_format_stops_the_run(self):
        (self.files / "a.txt").write_text("a")
        with model() as (url, calls, _, _):
            output = self.run_cli(self.files, "-u", url, "-m", "mock", "-t", "{YYMMDD}", ok=False)
            self.assertIn("{YYMMDD} is a date format, not a field", output)
            output = self.run_cli(self.files, "-u", url, "-m", "mock", "-t", "{date}", "--date-format", "QQ", ok=False)
            self.assertIn("--date-format QQ is not a date format", output)
        self.assertEqual(calls, [])
        self.assertTrue((self.files / "a.txt").exists())

    def test_without_recursion_only_root_files_are_counted(self):
        sub = self.files / "sub"
        sub.mkdir()
        (sub / "nested.txt").write_text("nested")
        (self.files / "root.txt").write_text("root")
        with model() as (url, calls, _, _):
            output = self.run_cli(self.files, "-u", url, "-m", "mock")
        self.assertEqual(len(calls), 1)
        self.assertIn("100% || 1/1 Files", output)
        self.assertTrue((sub / "nested.txt").exists())

    def test_price_from_catalog_estimates_and_reports_spend(self):
        for name in ("a.txt", "b.txt"):
            (self.files / name).write_text("words " * 40)
        with catalog(PRICES) as (prices, hits), model(usage=(1000, 20)) as (url, calls, _, _):
            self.env["AI_RENAMER_PRICES_URL"] = prices
            output = self.run_cli(self.files, "-p", "openai", "-u", url + "/v1", "-m", "mock",
                                  "--price", "alibaba/qwen4-35b-a3b", "--budget", "1")
        self.assertEqual(hits, ["/api.json"])
        self.assertIn("Prices: $0.2000 in, $1.0000 out per million tokens (alibaba on models.dev)", output)
        self.assertIn("Estimate: 2 files, about $", output)
        self.assertIn("(budget $1.0000)", output)
        # 2 x (1000 x $0.20 + 20 x $1.00) per million tokens
        self.assertIn("Spent: about $0.0005 (budget $1.0000).", output)
        self.assertEqual(len(calls), 2)
        self.assertTrue(all(body["max_completion_tokens"] == 2048 for _, _, body in calls))
        saved = json.loads((self.home / "ai-renamer.json").read_text())
        self.assertNotIn("budget", json.dumps(saved))

    def test_price_found_by_model_name_alone(self):
        (self.files / "a.txt").write_text("a")
        with catalog(PRICES) as (prices, _), model(usage=(10, 2)) as (url, calls, _, _):
            self.env["AI_RENAMER_PRICES_URL"] = prices
            output = self.run_cli(self.files, "-u", url, "-m", "mock", "--price", "solo-model")
            self.assertIn("Prices: $3.0000 in, $15.0000 out per million tokens (other on models.dev)", output)
            self.assertIn("Estimate: 1 file, about $", output)
            self.assertNotIn("num_predict", json.dumps(calls[0][2]))
            output = self.run_cli(self.files, "-u", url, "-m", "mock", "--price", "nope/none", ok=False)
            self.assertIn("Cannot read prices for nope/none: model not found in the price catalog", output)

    def test_budget_skips_files_once_reservations_would_pass_it(self):
        for index in range(4):
            (self.files / f"f{index}.txt").write_text("x" * 400)
        with model() as (url, calls, _, _):
            output = self.run_cli(self.files, "-u", url, "-m", "mock", "--jobs", "1",
                                  "--price-in", "1000", "--price-out", "1000",
                                  "--max-output", "100", "--budget", "5")
        self.assertIn("at most $", output)
        self.assertIn("Skipped to stay within the budget", output)
        self.assertIn("to stay within the budget.", output)
        # Each request holds (400 + 1500 + 100) tokens x $1000 per million = $2.00,
        # and without usage in the answer the whole $2.00 counts as spent.
        self.assertEqual(len(calls), 2)
        self.assertIn("Spent: about $4.0000 (budget $5.0000). Skipped 2 files to stay within the budget.", output)
        self.assertTrue(all(body["options"]["num_predict"] == 100 for _, _, body in calls))
        renamed = len(list(self.files.glob("quarterly-report*.txt")))
        self.assertEqual(renamed, len(calls))
        self.assertEqual(len(list(self.files.glob("f*.txt"))), 4 - len(calls))

    def test_cost_options_are_checked_before_any_work(self):
        (self.files / "a.txt").write_text("a")
        cases = [
            (["--price-in", "abc", "--price-out", "1"], "--price-in takes US dollars per million tokens"),
            (["--price-in", "1"], "Give --price-in and --price-out together."),
            (["--budget", "5000", "--price-in", "1", "--price-out", "1"], "--budget takes US dollars"),
            (["--max-output", "0"], "--max-output takes a whole number of tokens"),
            (["-p", "openai", "--budget", "1"], "--budget needs a price"),
        ]
        with model() as (url, calls, _, _):
            for args, message in cases:
                output = self.run_cli(self.files, "-u", url, "-m", "mock", *args, ok=False)
                self.assertIn(message, output)
        self.assertEqual(calls, [])
        self.assertTrue((self.files / "a.txt").exists())
    def test_a_taken_name_is_asked_about_again(self):
        (self.files / "quarterly-report.txt").write_text("existing")
        (self.files / "notes.txt").write_text("notes")
        with model(["Quarterly Report", "Annual Summary"]) as (url, calls, _, _):
            output = self.run_cli(self.files / "notes.txt", "-u", url, "-m", "mock")
        self.assertEqual(len(calls), 2)
        self.assertNotIn("different name", calls[0][2]["prompt"])
        self.assertIn('I want a different name than: "quarterly-report"', calls[1][2]["prompt"])
        self.assertIn("Renamed: notes.txt to annual-summary.txt", output)
        self.assertEqual((self.files / "annual-summary.txt").read_text(), "notes")
        self.assertEqual((self.files / "quarterly-report.txt").read_text(), "existing")

    def test_a_number_is_added_after_three_asks_and_a_file_keeps_its_own_name(self):
        (self.files / "quarterly-report.txt").write_text("existing")
        (self.files / "notes.txt").write_text("notes")
        with model() as (url, calls, _, _):
            self.run_cli(self.files / "notes.txt", "-u", url, "-m", "mock")
            self.assertEqual(len(calls), 3)
            self.assertIn('than: "quarterly-report"', calls[2][2]["prompt"])
            self.assertEqual((self.files / "quarterly-report1.txt").read_text(), "notes")
            output = self.run_cli(self.files / "quarterly-report.txt", "-u", url, "-m", "mock")
            self.assertEqual(len(calls), 4)
        self.assertEqual((self.files / "quarterly-report.txt").read_text(), "existing")
        self.assertNotIn("Rename error", output)

    def test_a_budget_allows_one_ask_per_file(self):
        (self.files / "quarterly-report.txt").write_text("existing")
        (self.files / "notes.txt").write_text("notes")
        with model(usage=(1000, 10)) as (url, calls, _, _):
            self.run_cli(self.files / "notes.txt", "-u", url, "-m", "mock",
                         "--price-in", "1", "--price-out", "1", "--budget", "1")
        self.assertEqual(len(calls), 1)
        self.assertEqual((self.files / "quarterly-report1.txt").read_text(), "notes")

    def test_spent_counts_every_ask(self):
        (self.files / "quarterly-report.txt").write_text("existing")
        (self.files / "notes.txt").write_text("notes")
        with model(["Quarterly Report", "Annual Summary"], usage=(1000000, 0)) as (url, calls, _, _):
            output = self.run_cli(self.files / "notes.txt", "-u", url, "-m", "mock",
                                  "--price-in", "1", "--price-out", "1")
        self.assertEqual(len(calls), 2)
        self.assertIn("Spent: about $2.0000", output)

    def test_subfolders_by_file_type_and_rollback(self):
        (self.files / "photo.PNG").write_bytes(PNG)
        (self.files / "notes.txt").write_text("notes")
        with model("Quarterly Report") as (url, calls, _, _):
            output = self.run_cli(self.files, "-u", url, "-m", "mock", "--subfolders", "file-type")
            self.assertIn("Renamed: photo.PNG to images/quarterly-report.png", output)
            self.assertIn("Renamed: notes.txt to text/quarterly-report.txt", output)
            self.assertEqual((self.files / "images/quarterly-report.png").read_bytes(), PNG)
            self.assertEqual((self.files / "text/quarterly-report.txt").read_text(), "notes")
            # A file already in its folder stays there.
            self.run_cli(self.files, "-s", "true", "-u", url, "-m", "mock", "--subfolders", "file-type")
        self.assertEqual(sorted(str(p.relative_to(self.files)) for p in self.files.rglob("*")),
                         ["images", "images/quarterly-report.png", "text", "text/quarterly-report.txt"])
        run = re.search(r"Run ID: (\S+)", output).group(1)
        self.assertIn("restored 2 file(s)", self.run_cli("--rollback", run))
        self.assertEqual((self.files / "photo.PNG").read_bytes(), PNG)
        self.assertEqual((self.files / "notes.txt").read_text(), "notes")

    def test_subfolders_by_date_and_by_field(self):
        old = self.files / "old.txt"
        old.write_text("old")
        when = time.mktime((2024, 3, 9, 12, 0, 0, 0, 0, -1))
        os.utime(old, (when, when))
        with model("Old Notes") as (url, _, _, _):
            self.run_cli(old, "-u", url, "-m", "mock", "--subfolders", "date")
        self.assertEqual((self.files / "2024/03/old-notes.txt").read_text(), "old")
        (self.files / "bill.txt").write_text("bill")
        (self.files / "memo.txt").write_text("memo")
        with model('{"title": "Invoice", "company": "Acme Corp"}') as (url, calls, _, _):
            output = self.run_cli(self.files / "bill.txt", "-u", url, "-m", "mock", "--subfolders", "company")
            self.assertIn("company", calls[0][2]["prompt"])
            self.assertIn("title", calls[0][2]["prompt"])
        self.assertIn("Renamed: bill.txt to acme-corp/invoice.txt", output)
        with model('{"title": "Memo", "company": null}') as (url, _, _, _):
            self.run_cli(self.files / "memo.txt", "-u", url, "-m", "mock", "--subfolders", "company")
        self.assertEqual((self.files / "memo.txt").read_text(), "memo")
        self.assertEqual(sorted(p.name for p in self.files.iterdir() if p.is_dir()), ["2024", "acme-corp"])

    def test_subfolders_in_a_dry_run_and_its_checks(self):
        (self.files / "a.txt").write_text("a")
        (self.files / "b.txt").write_text("b")
        with model("Quarterly Report") as (url, _, _, _):
            output = self.run_cli(self.files, "-u", url, "-m", "mock", "--subfolders", "file-type", "--dry-run",
                                  "--jobs", "1")
            self.assertEqual(sorted(re.findall(r"Would rename: \S+ to (\S+)", output)),
                             ["text/quarterly-report.txt", "text/quarterly-report1.txt"])
            self.assertFalse((self.files / "text").exists())
            self.assertIn("renamed 2,", self.run_cli("--apply"))
            self.assertEqual(sorted(p.read_text() for p in (self.files / "text").iterdir()), ["a", "b"])
            output = self.run_cli(self.files, "-u", url, "--subfolders", "{x}", ok=False)
        self.assertIn("--subfolders takes off, file-type, date or a field like company", output)

    def test_dry_run_renames_nothing_and_apply_uses_its_names(self):
        (self.files / "a.txt").write_text("a")
        (self.files / "b.txt").write_text("b")
        with model() as (url, calls, _, _):
            output = self.run_cli(self.files, "-u", url, "-m", "mock", "--dry-run", "--jobs", "1")
        self.assertEqual(len(calls), 4)
        self.assertIn("Dry run: nothing will be renamed.", output)
        self.assertEqual(output.count("⚪ Would rename: "), 2, output)
        self.assertNotIn("🟢", output)
        self.assertEqual(sorted(p.name for p in self.files.iterdir()), ["a.txt", "b.txt"])
        saved = json.loads((self.home / "ai-renamer.json").read_text())
        self.assertNotIn("dry", json.dumps(saved))
        plan = re.search(r"ai-renamer --apply (\S+)", output).group(1)
        output = self.run_cli("--apply")
        self.assertIn(f"Applied plan {plan}: renamed 2, already renamed 0, not renamed 0.", output)
        self.assertEqual(sorted(p.read_text() for p in self.files.glob("quarterly-report*.txt")), ["a", "b"])
        output = self.run_cli("--apply", plan)
        self.assertIn("renamed 0, already renamed 2, not renamed 0.", output)
        run = re.search(r"Run ID: (\S+)", self.run_cli("--apply", plan)).group(1)
        self.assertIn("restored 0 file(s)", self.run_cli("--rollback", run))

    def test_apply_leaves_changed_files_and_taken_names_alone(self):
        (self.files / "a.txt").write_text("a")
        (self.files / "b.txt").write_text("b")
        (self.files / "c.txt").write_text("c")
        with model() as (url, calls, _, _):
            output = self.run_cli(self.files, "-u", url, "-m", "mock", "--dry-run", "--jobs", "1")
        planned = dict(re.findall(r"Would rename: (\S+) to (\S+)", output))
        (self.files / "a.txt").write_text("edited")
        (self.files / planned["b.txt"]).write_text("someone else")
        output = self.run_cli("--apply", ok=False)
        self.assertIn("a.txt: the file changed or moved since the dry run", output)
        self.assertIn("b.txt: the planned name is taken now", output)
        self.assertIn("renamed 1, already renamed 0, not renamed 2.", output)
        self.assertEqual((self.files / "a.txt").read_text(), "edited")
        self.assertEqual((self.files / "b.txt").read_text(), "b")
        self.assertEqual((self.files / planned["b.txt"]).read_text(), "someone else")
        self.assertEqual((self.files / planned["c.txt"]).read_text(), "c")
        run = re.search(r"Run ID: (\S+)", output).group(1)
        self.run_cli("--rollback", run)
        self.assertEqual((self.files / "c.txt").read_text(), "c")

    def watch(self, url, *extra):
        process = subprocess.Popen(
            [BINARY, self.files, "-u", url, "-m", "mock", "--watch", "--watch-every", "1", *extra,
             "+RTS", "--threads", "2", "-RTS"],
            env=self.env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        self.addCleanup(lambda: process.poll() is None and process.kill())
        state = Path(self.env["XDG_STATE_HOME"]) / "ai-renamer"
        deadline = time.monotonic() + 10
        while not list(state.glob("*.journal")) and process.poll() is None and time.monotonic() < deadline:
            time.sleep(0.05)
        self.assertIsNone(process.poll(), process.communicate()[0] if process.poll() is not None else "")
        return process

    def wait_for(self, check, seconds=10):
        deadline = time.monotonic() + seconds
        while not check() and time.monotonic() < deadline:
            time.sleep(0.05)
        return check()

    def stop(self, process):
        process.send_signal(signal.SIGINT)
        stdout, stderr = process.communicate(timeout=10)
        return process.returncode, stdout + stderr

    def test_watch_renames_new_files_and_leaves_old_ones(self):
        (self.files / "old.txt").write_text("old")
        with model() as (url, calls, _, _):
            process = self.watch(url)
            (self.files / ".hidden.txt").write_text("hidden")
            (self.files / "new.txt").write_text("new")
            renamed = self.files / "quarterly-report.txt"
            self.assertTrue(self.wait_for(renamed.exists), sorted(p.name for p in self.files.iterdir()))
            time.sleep(2.5)
            code, output = self.stop(process)
        self.assertEqual(code, 0, output)
        self.assertEqual(len(calls), 1, output)
        self.assertEqual(renamed.read_text(), "new")
        self.assertEqual((self.files / "old.txt").read_text(), "old")
        self.assertTrue((self.files / ".hidden.txt").exists())
        self.assertIn("Watching", output)
        self.assertIn("Stopped watching.", output)
        run = re.search(r"Run ID: (\S+)", output).group(1)
        self.assertIn("restored 1 file(s)", self.run_cli("--rollback", run))
        self.assertEqual((self.files / "new.txt").read_text(), "new")

    def test_watch_waits_for_downloads_to_finish(self):
        (self.files / "early.txt").write_text("")
        with model() as (url, calls, _, _):
            process = self.watch(url, "--pattern", "*.txt")
            (self.files / "photo.txt.crdownload").write_text("partial")
            time.sleep(2.5)
            self.assertEqual(calls, [])
            (self.files / "photo.txt.crdownload").rename(self.files / "photo.txt")
            (self.files / "early.txt").write_text("arrived")
            self.assertTrue(self.wait_for(lambda: len(list(self.files.glob("quarterly-report*.txt"))) == 2))
            code, output = self.stop(process)
        self.assertEqual(code, 0, output)
        # Both files get the same name from the mock. If the first rename lands
        # before the second answer is checked, the second file is asked twice
        # more, as for any taken name; otherwise it just gets a number.
        self.assertIn(len(calls), (2, 4), output)
        self.assertEqual(sorted(p.read_text() for p in self.files.glob("quarterly-report*.txt")), ["arrived", "partial"])

    def test_watch_options_are_checked(self):
        (self.files / "a.txt").write_text("a")
        output = self.run_cli(self.files, "--watch", "--dry-run", ok=False)
        self.assertIn("--watch and --dry-run cannot be used together.", output)
        output = self.run_cli(self.files, "--watch", "--watch-every", "0", ok=False)
        self.assertIn("--watch-every takes whole seconds", output)
        with model() as (url, calls, _, _):
            output = self.run_cli(self.files / "a.txt", "-u", url, "-m", "mock", "--watch", ok=False)
        self.assertIn("--watch needs a folder", output)
        self.assertEqual(calls, [])

    def test_apply_without_a_dry_run_says_so(self):
        output = self.run_cli("--apply", ok=False)
        self.assertIn("no dry run to apply", output)
        output = self.run_cli("--apply", "not-an-id", ok=False)
        self.assertIn("invalid plan ID", output)

    def test_photo_details_go_in_the_prompt(self):
        photo = self.files / "IMG_0001.jpg"
        photo.write_bytes(exif_jpeg())
        with model("Beach Sunset") as (url, calls, _, _):
            self.run_cli(photo, "-u", url, "-m", "mock", "--subfolders", "date")
            prompt = calls[0][2]["prompt"]
            self.assertIn("Photo details:\nTaken: 2024-05-01 14:30\nCamera: Apple iPhone 15\n"
                          "Place: latitude 32.0853, longitude 34.7818", prompt)
            self.assertEqual(base64.b64decode(calls[0][2]["images"][0]), exif_jpeg())
        # The folder is the day the photo was taken, not the day the file changed.
        self.assertEqual((self.files / "2024/05/beach-sunset.jpg").read_bytes(), exif_jpeg())

    def test_hide_location_leaves_the_place_out_of_prompt_and_image(self):
        photo = self.files / "IMG_0002.JPG"
        photo.write_bytes(exif_jpeg())
        with model("Beach Sunset") as (url, calls, _, _):
            self.run_cli(photo, "-u", url, "-m", "mock", "--hide-location")
            prompt = calls[0][2]["prompt"]
            self.assertIn("Taken: 2024-05-01 14:30", prompt)
            self.assertNotIn("Place", prompt)
            sent = base64.b64decode(calls[0][2]["images"][0])
            self.assertEqual(len(sent), len(exif_jpeg()))
            self.assertNotIn(struct.pack(">6I", 32, 1, 5, 1, 708, 100), sent)
            self.assertIn(b"iPhone 15", sent)
        self.assertEqual((self.files / "beach-sunset.jpg").read_bytes(), exif_jpeg())

    def test_taken_in_a_template(self):
        photo = self.files / "IMG_0003.jpg"
        photo.write_bytes(exif_jpeg())
        plain = self.files / "notes.txt"
        plain.write_text("notes")
        when = time.mktime((2023, 7, 4, 12, 0, 0, 0, 0, -1))
        os.utime(plain, (when, when))
        with model('{"title": "Beach"}') as (url, _, _, _):
            output = self.run_cli(self.files, "-u", url, "-m", "mock", "--template", "{taken}_{title}", "--jobs", "1")
        self.assertIn("to 2024-05-01_beach.jpg", output)
        # A file that is not a photo uses the day it changed.
        self.assertIn("to 2023-07-04_beach.txt", output)

    def test_heic_and_avif_are_sent_as_jpeg(self):
        bin_dir = fake_converter(self.root / "bin", "magick")
        self.env["PATH"] = str(bin_dir)
        heic = self.files / "IMG_0004.HEIC"
        heic.write_bytes(b"\0\0\0\x18ftypheic" + b"\0" * 16)
        with model("Mountain Lake") as (url, calls, _, _):
            output = self.run_cli(heic, "-u", url, "-m", "mock")
            self.assertEqual(base64.b64decode(calls[0][2]["images"][0]), b"\xff\xd8converted\xff\xd9")
        self.assertIn("Renamed: IMG_0004.HEIC to mountain-lake.heic", output)
        args = (bin_dir / "magick.args").read_text().split("\n")
        self.assertEqual(args[0], f"heic:{heic.resolve()}[0]")
        self.assertIn("2048x2048>", args)

    def test_photos_without_a_converter(self):
        empty = self.root / "empty-bin"
        empty.mkdir()
        self.env["PATH"] = str(empty)
        (self.files / "a.gif").write_bytes(b"GIF89a" + b"\0" * 10)
        (self.files / "b.avif").write_bytes(b"\0\0\0\x18ftypavif" + b"\0" * 16)
        with model("Cat Picture") as (url, calls, _, _):
            output = self.run_cli(self.files / "a.gif", "-u", url, "-m", "mock")
            self.assertEqual(base64.b64decode(calls[0][2]["images"][0]), b"GIF89a" + b"\0" * 10)
            self.assertIn("Renamed: a.gif to cat-picture.gif", output)
            output = self.run_cli(self.files / "b.avif", "-u", url, "-m", "mock", ok=False)
            self.assertIn("install ImageMagick", output)
            self.assertEqual(len(calls), 1)
        self.assertTrue((self.files / "b.avif").exists())

    def test_batch_sends_a_file_to_doubleword_and_renames_with_the_answers(self):
        (self.files / "a.txt").write_text("first")
        (self.files / "b.txt").write_text("second")
        with batch_server() as (url, seen):
            output = self.run_cli(self.files, "--provider", "doubleword", "-u", url + "/v1", "--api-key", "dw-key",
                                  "-m", "qwen", "--batch")
        self.assertIn("Collected 2 requests.", output)
        self.assertIn("Batch batch_1 sent.", output)
        self.assertIn("Read 2 answers from the batch.", output)
        self.assertEqual(sorted(p.name for p in self.files.iterdir()), ["batch-r0.txt", "batch-r1.txt"])
        self.assertEqual(sorted(p.read_text() for p in self.files.iterdir()), ["first", "second"])
        self.assertEqual(seen["live"], [])
        [lines] = seen["uploads"]
        self.assertEqual([(line["method"], line["url"], line["body"]["model"]) for line in lines],
                         [("POST", "/v1/chat/completions", "qwen")] * 2)
        self.assertEqual(seen["batches"], [{"input_file_id": "file-in", "endpoint": "/v1/chat/completions",
                                            "completion_window": "24h"}])
        self.assertEqual(set(seen["keys"]), {"Bearer dw-key"})

    def test_batch_asks_again_on_its_own_for_a_taken_name(self):
        (self.files / "a.txt").write_text("first")
        (self.files / "batch-r0.txt").write_text("already here")
        with batch_server() as (url, seen):
            output = self.run_cli(self.files, "--provider", "openai", "-u", url, "--api-key", "k", "-m", "gpt",
                                  "--batch", "--batch-window", "1h", "--pattern", "a.txt")
        self.assertIn("1 requests were not in the batch and were sent on their own.", output)
        self.assertEqual(seen["batches"][0]["completion_window"], "1h")
        self.assertEqual(len(seen["live"]), 1)
        self.assertEqual((self.files / "live-name.txt").read_text(), "first")
        self.assertEqual((self.files / "batch-r0.txt").read_text(), "already here")

    def test_batch_sends_openrouter_its_requests_inline_and_dry_runs(self):
        (self.files / "a.txt").write_text("first")
        (self.files / "b.txt").write_text("second")
        with batch_server() as (url, seen):
            output = self.run_cli(self.files, "--provider", "openrouter", "-u", url + "/api", "--api-key", "or-key",
                                  "-m", "google/gemini-3-flash", "--batch", "--dry-run")
        self.assertIn("Read 2 answers from the batch.", output)
        self.assertIn("Dry run", output)
        self.assertEqual(sorted(p.name for p in self.files.iterdir()), ["a.txt", "b.txt"])
        self.assertIn("batch-r0.txt", output)
        self.assertEqual(seen["uploads"], [])
        self.assertEqual(seen["live"], [])
        [batch] = seen["batches"]
        self.assertEqual((batch["model"], batch["endpoint"]), ("google/gemini-3-flash", "/v1/chat/completions"))
        self.assertEqual(sorted(r["custom_id"] for r in batch["requests"]), ["r0", "r1"])
        self.assertTrue(all(r["body"]["model"] == "google/gemini-3-flash" for r in batch["requests"]))

    def test_batch_needs_a_provider_with_a_batch_api(self):
        (self.files / "a.txt").write_text("first")
        output = self.run_cli(self.files, "-m", "llava", "--batch", ok=False)
        self.assertIn("--batch works with the openai, doubleword and openrouter providers", output)
        output = self.run_cli(self.files, "--batch", "--watch", ok=False)
        self.assertIn("--watch and --batch cannot be used together.", output)
        output = self.run_cli(self.files, "--batch", "--budget", "1", ok=False)
        self.assertIn("--budget cannot be used with --batch", output)
        self.assertEqual([p.name for p in self.files.iterdir()], ["a.txt"])

@unittest.skipUnless(sys.platform == "linux" and shutil.which("cc"), "needs Linux and a C compiler")
class RenamerWithoutRenameNoreplace(Renamer):
    """Rerun every CLI test as if the filesystem rejected RENAME_NOREPLACE, like 9p does."""

    @classmethod
    def setUpClass(cls):
        temp = tempfile.TemporaryDirectory()
        cls.addClassCleanup(temp.cleanup)
        source = Path(temp.name) / "einval.c"
        source.write_text(
            "#include <errno.h>\n"
            "int renameat2(int a, const char *b, int c, const char *d, unsigned e) {\n"
            "  errno = EINVAL;\n"
            "  return -1;\n"
            "}\n")
        cls.shim = str(Path(temp.name) / "einval.so")
        subprocess.run(["cc", "-shared", "-fPIC", source, "-o", cls.shim], check=True)

    def setUp(self):
        super().setUp()
        self.env["LD_PRELOAD"] = self.shim

