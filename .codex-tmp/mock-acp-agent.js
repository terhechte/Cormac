#!/usr/bin/env node

const readline = require("readline");

let nextSession = 1;
let currentSession = null;

const rl = readline.createInterface({
  input: process.stdin,
  crlfDelay: Infinity,
});

function write(message) {
  process.stdout.write(JSON.stringify(message) + "\n");
}

function result(id, payload) {
  write({ jsonrpc: "2.0", id, result: payload });
}

function notify(update) {
  write({
    jsonrpc: "2.0",
    method: "session/update",
    params: {
      sessionId: currentSession,
      update,
    },
  });
}

rl.on("line", (line) => {
  if (!line.trim()) return;

  let message;
  try {
    message = JSON.parse(line);
  } catch (error) {
    return;
  }

  switch (message.method) {
    case "initialize":
      result(message.id, {
        protocolVersion: 1,
        agentInfo: { name: "mock-acp-agent", title: "Mock ACP Agent", version: "0.1.0" },
        agentCapabilities: {
          loadSession: true,
          promptCapabilities: { image: false, audio: false, embeddedContext: false },
        },
      });
      break;

    case "session/new":
      currentSession = `mock-session-${nextSession++}`;
      result(message.id, {
        sessionId: currentSession,
        modes: { currentModeId: "test", availableModes: [{ id: "test", name: "Test" }] },
        models: { currentModelId: "mock-model", availableModels: [{ modelId: "mock-model", name: "Mock Model" }] },
      });
      break;

    case "session/load":
      currentSession = message.params?.sessionId || "mock-session-loaded";
      result(message.id, {
        sessionId: currentSession,
        modes: { currentModeId: "loaded", availableModes: [{ id: "loaded", name: "Loaded" }] },
        models: { currentModelId: "mock-model", availableModels: [{ modelId: "mock-model", name: "Mock Model" }] },
      });
      break;

    case "session/prompt": {
      currentSession = message.params?.sessionId || currentSession;
      const text = (message.params?.prompt || [])
        .filter((block) => block.type === "text")
        .map((block) => block.text)
        .join(" ");

      notify({ sessionUpdate: "agent_thought_chunk", content: { type: "text", text: "Considering prompt... " } });
      notify({ sessionUpdate: "tool_call", toolCallId: "mock-tool-1", title: "Mock tool", kind: "read", status: "pending" });
      notify({ sessionUpdate: "tool_call_update", toolCallId: "mock-tool-1", title: "Mock tool", status: "completed" });
      notify({
        sessionUpdate: "plan",
        entries: [
          { content: "Receive prompt", priority: "medium", status: "completed" },
          { content: "Return deterministic response", priority: "medium", status: "in_progress" },
        ],
      });
      notify({ sessionUpdate: "agent_message_chunk", content: { type: "text", text: `Echo: ${text}` } });
      notify({ sessionUpdate: "usage_update", used: 42, size: 100 });
      result(message.id, {
        stopReason: "end_turn",
        usage: { inputTokens: 5, outputTokens: 7, totalTokens: 12 },
      });
      break;
    }

    case "session/cancel":
      result(message.id, {});
      break;

    case "session/close":
      result(message.id, {});
      process.exit(0);
      break;

    default:
      write({
        jsonrpc: "2.0",
        id: message.id,
        error: { code: -32601, message: `Unknown method: ${message.method}` },
      });
  }
});
