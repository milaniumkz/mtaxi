const assert = require("node:assert/strict");
const fs = require("node:fs/promises");
const os = require("node:os");
const path = require("node:path");
const test = require("node:test");
const { Client } = require("whatsapp-web.js");
const { WhatsAppLocalAuth } = require("../src/whatsapp_browser");

test("WhatsApp initializes and closes Chromium with an isolated profile", {
  skip: !process.env.MTAXI_TEST_CHROMIUM && "set MTAXI_TEST_CHROMIUM to a local Chromium binary",
  timeout: 25000,
}, async () => {
  const dataPath = await fs.mkdtemp(path.join(os.tmpdir(), "mtaxi-whatsapp-test-"));
  const client = new Client({
    authStrategy: new WhatsAppLocalAuth({ dataPath }),
    puppeteer: {
      executablePath: process.env.MTAXI_TEST_CHROMIUM,
      args: [
        "--no-sandbox",
        "--no-proxy-server",
        "--disable-background-networking",
        "--host-resolver-rules=MAP * ~NOTFOUND",
      ],
    },
  });

  client.initWebVersionCache = async function () {
    await this.pupPage.setRequestInterception(true);
    this.pupPage.on("request", request => {
      if (request.isNavigationRequest()) {
        return request.respond({
          status: 200,
          contentType: "text/html",
          body: "<main>Synthetic MTaxi test</main>",
        });
      }
      return request.abort();
    });
  };
  client.inject = async function () {
    const content = await this.pupPage.evaluate(() =>
      document.querySelector("main").textContent);
    assert.equal(content, "Synthetic MTaxi test");
  };

  try {
    await client.initialize();
    assert.equal(client.pupBrowser.isConnected(), true);
    await client.destroy();
    assert.equal(client.pupBrowser.connected, false);
  } finally {
    try {
      if (client.pupBrowser?.connected) await client.pupBrowser.close();
    } finally {
      await fs.rm(dataPath, { recursive: true, force: true });
    }
  }
});
