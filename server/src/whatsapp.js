const path = require("node:path");
const { reportAdminEvent } = require("./admin_events");

let client;
let state = "idle";
let qr = null;
let generation = 0;
const sentCodes = new Set();

function enabled(env = process.env) {
  return env.MTAXI_SMS_PROVIDER?.trim().toLowerCase() === "whatsapp";
}

function setState(next, image = null) {
  const wasReady = state === "ready";
  state = next;
  qr = image;
  if ((wasReady && next !== "ready") || next === "error") {
    void reportAdminEvent("WHATSAPP_DISCONNECTED", "WhatsApp недоступен",
      "Откройте настройки WhatsApp в админке и проверьте подключение.",
      `whatsapp-disconnected:${Math.floor(Date.now() / 300000)}`);
  }
}

function start() {
  if (!enabled() || client) return;
  setState("connecting");
  const current = ++generation;
  try {
    const { Client } = require("whatsapp-web.js");
    const { WhatsAppLocalAuth } = require("./whatsapp_browser");
    const QRCode = require("qrcode");
    const args = [];
    if (process.env.MTAXI_WHATSAPP_NO_SANDBOX === "true") args.push("--no-sandbox");
    if (process.env.MTAXI_WHATSAPP_CHROME_PROXY) {
      args.push(`--proxy-server=${process.env.MTAXI_WHATSAPP_CHROME_PROXY}`);
    }
    const connection = new Client({
      authTimeoutMs: 30000,
      authStrategy: new WhatsAppLocalAuth({
        dataPath: path.resolve(process.env.MTAXI_WHATSAPP_SESSION_DIR || "/var/lib/mtaxi/whatsapp"),
      }),
      puppeteer: { executablePath: process.env.MTAXI_WHATSAPP_CHROME || "/usr/bin/chromium", args },
    });
    client = connection;
    const disconnect = async () => {
      if (generation !== current) return;
      generation++;
      setState("error");
      try {
        await connection.destroy();
      } catch (_) {
        // Chromium may have already exited.
      } finally {
        if (client === connection) client = null;
      }
    };
    let qrVersion = 0;
    connection.on("qr", async (value) => {
      if (generation !== current) return;
      const version = ++qrVersion;
      setState("pairing");
      try {
        const image = await QRCode.toDataURL(value);
        if (generation === current && version === qrVersion && state === "pairing") qr = image;
      } catch (_) {
        await disconnect();
      }
    });
    connection.on("authenticated", () => {
      if (generation === current) setState("connecting");
    });
    connection.on("ready", () => {
      if (generation === current) setState("ready");
    });
    connection.on("auth_failure", disconnect);
    connection.on("disconnected", disconnect);
    connection.on("message_ack", (message, ack) => {
      if (ack !== -1 || !sentCodes.has(message.id._serialized)) return;
      void reportAdminEvent("LOGIN_CODE_SEND_FAILED", "Код входа не доставлен",
        "WhatsApp сообщил об ошибке доставки кода.", `whatsapp-ack-failed:${message.id._serialized}`);
    });
    void connection.initialize().catch((error) => {
      console.error("WhatsApp initialization failed", error?.name || "Error");
      return disconnect();
    });
  } catch (_) {
    client = null;
    setState("error");
  }
}

async function stop() {
  generation++;
  const connection = client;
  client = null;
  state = "idle";
  qr = null;
  await connection?.destroy().catch(() => {});
}

function status() {
  return { success: true, state: enabled() ? state : "disabled", qr: enabled() ? qr : null };
}

async function sendCode(phone, message) {
  const connection = client;
  if (state !== "ready" || !connection) throw new Error("WhatsApp unavailable");
  let timer;
  try {
    return await Promise.race([
      (async () => {
        const recipient = await connection.getNumberId(phone.replace(/\D/g, ""));
        if (!recipient) throw new Error("Recipient unavailable");
        const sent = await connection.sendMessage(recipient._serialized, message, { waitUntilMsgSent: true });
        const id = sent.id._serialized;
        sentCodes.add(id);
        setTimeout(() => sentCodes.delete(id), 300000).unref();
        return id;
      })(),
      new Promise((_, reject) => {
        timer = setTimeout(() => reject(new Error("WhatsApp send timed out")), 8000);
      }),
    ]);
  } finally {
    clearTimeout(timer);
  }
}

module.exports = { enabled, start, stop, status, sendCode };
