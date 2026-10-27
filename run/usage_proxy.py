#!/usr/bin/env python3
"""usage_proxy: 本地 OpenAI 兼容转发代理，只为 token 基准采集用量。

chyan 不解析 SSE 里的 usage（只取 prompt/completion），也不记录缓存 token。
本代理做三件事，不改变模型与提示内容：
1. 给流式请求补 stream_options.include_usage，让 provider 在结尾回传 usage
2. 补 x-opencode-session（opencode-go 必需）
3. 主请求补 reasoning_effort=max（chyan 主链路不发该字段），与其它客户端对齐

每完成一次上游调用，向 --log 追加一行 JSON（usage 原样保留）。
用法: python3 run/usage_proxy.py --port 38471 --target https://opencode.ai/inference/go \
        --log results/evidence/chyan-werkzeug/usage.jsonl --session-id <uuid>
"""
import argparse, json, sys, threading, time, uuid
from http.client import HTTPConnection, HTTPSConnection
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlsplit

ARGS = None
LOG_LOCK = threading.Lock()
SESSION_ID = ""

HOP_HEADERS = {"host", "content-length", "connection", "transfer-encoding", "accept-encoding"}


def log_usage(rec):
    with LOG_LOCK, open(ARGS.log, "a", encoding="utf-8") as f:
        f.write(json.dumps(rec, ensure_ascii=False) + "\n")


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, fmt, *a):
        pass

    def _target(self):
        base = urlsplit(ARGS.target)
        conn_cls = HTTPSConnection if base.scheme == "https" else HTTPConnection
        conn = conn_cls(base.netloc, timeout=600)
        return conn, base.path.rstrip("/") + self.path

    def _headers(self):
        out = {}
        for k, v in self.headers.items():
            if k.lower() not in HOP_HEADERS:
                out[k] = v
        if self.headers.get("x-opencode-session") is None:
            out["x-opencode-session"] = SESSION_ID
        return out

    def _forward(self, method):
        length = int(self.headers.get("content-length") or 0)
        body = self.rfile.read(length) if length else b""
        payload = None
        if body:
            try:
                payload = json.loads(body)
            except Exception:
                payload = None

        stream = bool(payload and payload.get("stream"))
        if payload is not None:
            # chyan 主请求不发声字段：与 bench 其它端统一为 max；
            # 标题生成等辅助调用显式传 none，保持原样。
            payload.setdefault("reasoning_effort", "max")
            if stream:
                so = payload.get("stream_options") or {}
                so["include_usage"] = True
                payload["stream_options"] = so
            body = json.dumps(payload, ensure_ascii=False).encode()

        conn, path = self._target()
        started = time.time()
        try:
            conn.request(method, path, body=body or None, headers=self._headers())
            resp = conn.getresponse()
        except Exception as e:
            self.send_error(502, f"upstream: {e}")
            conn.close()
            return

        self.send_response(resp.status)
        for k, v in resp.getheaders():
            if k.lower() not in {"transfer-encoding", "connection", "content-length"}:
                self.send_header(k, v)
        self.send_header("transfer-encoding", "chunked")
        self.end_headers()

        usage = None
        raw = b""
        try:
            while True:
                chunk = resp.read(4096)
                if not chunk:
                    break
                raw += chunk
                self.wfile.write(b"%x\r\n%s\r\n" % (len(chunk), chunk))
                self.wfile.flush()
            self.wfile.write(b"0\r\n\r\n")
            self.wfile.flush()
        except Exception:
            pass

        # 提取 usage：流式在 SSE 末块，非流式在整体 JSON 里
        text = raw.decode("utf-8", "ignore")
        for line in text.splitlines():
            line = line.strip()
            if line.startswith("data:"):
                line = line[5:].strip()
            if not line or line == "[DONE]":
                continue
            try:
                obj = json.loads(line)
            except Exception:
                continue
            if isinstance(obj, dict) and obj.get("usage"):
                usage = obj["usage"]

        rec = {
            "ts": started,
            "elapsed": round(time.time() - started, 2),
            "path": self.path,
            "status": resp.status,
            "stream": stream,
            "model": (payload or {}).get("model"),
            "reasoning_effort": (payload or {}).get("reasoning_effort"),
            "messages": len((payload or {}).get("messages") or []),
            "tools": len((payload or {}).get("tools") or []),
            "usage": usage,
        }
        log_usage(rec)
        conn.close()

    def do_POST(self):
        self._forward("POST")

    def do_GET(self):
        self._forward("GET")


def main():
    global ARGS, SESSION_ID
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, default=38471)
    ap.add_argument("--target", default="https://opencode.ai/inference/go")
    ap.add_argument("--log", required=True)
    ap.add_argument("--session-id", default=str(uuid.uuid4()))
    ARGS = ap.parse_args()
    SESSION_ID = ARGS.session_id
    open(ARGS.log, "a").close()
    srv = ThreadingHTTPServer(("127.0.0.1", ARGS.port), Handler)
    print(f"usage_proxy on 127.0.0.1:{ARGS.port} -> {ARGS.target}", flush=True)
    srv.serve_forever()


if __name__ == "__main__":
    main()
