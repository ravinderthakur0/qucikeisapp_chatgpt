"""Authenticated calls through Codex's configured Cloudflare MCP server."""
import json
import selectors
import subprocess
import time


class CloudflareMcp:
    def __init__(self, account):
        self.account = account
        self.request_id = 0
        self.process = None

    def __enter__(self):
        self.process = subprocess.Popen(
            ["codex", "app-server", "--stdio"], stdin=subprocess.PIPE,
            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
            text=True, bufsize=1,
        )
        try:
            self.request("initialize", {
                "clientInfo": {"name": "quickies-d1-migration", "version": "1.0.0"},
                "capabilities": {"experimentalApi": True},
            })
            self.send({"method": "initialized"})
            self.thread = self.request("thread/start", {
                "ephemeral": True, "approvalPolicy": "never",
            })["thread"]["id"]
        except Exception:
            self.close()
            raise
        return self

    def close(self):
        if self.process is not None:
            self.process.terminate()
            try:
                self.process.wait(timeout=4)
            except subprocess.TimeoutExpired:
                self.process.kill()
                self.process.wait()

    def __exit__(self, *_):
        self.close()

    def send(self, message):
        self.process.stdin.write(json.dumps(message) + "\n")
        self.process.stdin.flush()

    def request(self, method, params):
        self.request_id += 1
        self.send({"id": self.request_id, "method": method, "params": params})
        deadline = time.monotonic() + 80
        with selectors.DefaultSelector() as ready:
            ready.register(self.process.stdout, selectors.EVENT_READ)
            while time.monotonic() < deadline:
                if not ready.select(max(0, deadline - time.monotonic())):
                    break
                line = self.process.stdout.readline()
                if not line:
                    raise RuntimeError("Codex Cloudflare connection closed")
                response = json.loads(line)
                if response.get("id") != self.request_id:
                    continue
                if "error" in response:
                    raise RuntimeError(response["error"]["message"])
                return response["result"]
        raise RuntimeError("Codex Cloudflare request timed out")

    def execute(self, code):
        reply = self.request("mcpServer/tool/call", {
            "threadId": self.thread, "server": "cloudflare", "tool": "execute",
            "arguments": {"code": code, "account_id": self.account},
        })
        text = "\n".join(item.get("text", "") for item in reply.get("content", []))
        if reply.get("isError"):
            if "quota" in text.lower() or "daily row" in text.lower():
                raise DailyQuota("Cloudflare reports the daily D1 quota has been reached")
            raise RuntimeError(text)
        return json.loads(text)

    def call(self, method, path, body=None, query=None):
        request = {"method": method, "path": path}
        if body is not None:
            request["body"] = body
        if query is not None:
            request["query"] = query
        return self.execute("async()=>{const r=await cloudflare.request("
                            + json.dumps(request) + ");return r.result;}")


class DailyQuota(RuntimeError):
    """Wait for the UTC reset before retrying a D1 write."""
