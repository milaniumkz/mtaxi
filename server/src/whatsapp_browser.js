const { LocalAuth } = require("whatsapp-web.js");

class WhatsAppLocalAuth extends LocalAuth {
  async afterBrowserInitialized() {
    await super.afterBrowserInitialized();
    // whatsapp-web.js 1.34.8 calls isConnected() during destroy and logout.
    const browser = this.client.pupBrowser;
    if (browser && typeof browser.isConnected !== "function") {
      browser.isConnected = () => browser.connected === true;
    }
  }
}

module.exports = { WhatsAppLocalAuth };
