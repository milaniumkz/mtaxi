const crypto = require("node:crypto");
const { queueAdminEventInStore } = require("./admin_events");
const { withStoreAsync, newId } = require("./store");
const { normalizeString } = require("./utils/values");
const { requireAdmin, addAudit } = require("./admin");

const ADMIN_USER_ID = "u_admin_70000000000";

function requireAuth(auth) {
  if (!auth?.user) {
    return {
      success: false,
      code: "UNAUTHENTICATED",
      error: "Пользователь не авторизован",
    };
  }
  return null;
}

function docId(value) {
  const text = normalizeString(value);
  return text.split("/").filter(Boolean).pop() || text;
}

function chatPath(chat) {
  return `chats/${chat.id}`;
}

function messagePath(message) {
  return `chat_messages/${message.id}`;
}

function supportKeyFor(userId, adminId = ADMIN_USER_ID) {
  return `users/${userId}|users/${adminId}`;
}

function ensureSupportChatInStore(store, user) {
  store.chats ||= [];
  store.chatMessages ||= [];
  const admin = store.users.find((item) => item.role === "admin") ||
    store.users.find((item) => item.id === ADMIN_USER_ID);
  const adminId = admin?.id || ADMIN_USER_ID;
  const supportChatKey = supportKeyFor(user.id, adminId);
  let chat = store.chats.find((item) => item.supportChatKey === supportChatKey);
  if (!chat) {
    chat = {
      id: newId("chat"),
      supportChatKey,
      userId: user.id,
      adminId,
      users: [`users/${user.id}`, `users/${adminId}`],
      lastMessage: "",
      lastMessageTime: null,
      unreadForUser: 0,
      unreadForAdmin: 0,
      createdAt: new Date().toISOString(),
      updatedAt: new Date().toISOString(),
    };
    store.chats.push(chat);
  }
  user.supportChatKey = supportChatKey;
  user.supportChatPath = chatPath(chat);
  return { chat, adminId, supportChatKey };
}

function publicChat(chat) {
  if (!chat) return null;
  return {
    ...chat,
    chatPath: chatPath(chat),
  };
}

function publicChatWithUser(store, chat) {
  const result = publicChat(chat);
  if (!result) return null;
  const user = store.users.find((item) => item.id === chat.userId);
  if (chat.guest === true) {
    result.user = { displayName: "Ошибка входа · " + chat.guestPhoneSuffix };
  }
  if (user) {
    result.user = {
      id: user.id,
      phone: user.phone,
      displayName: user.displayName,
      city: user.city,
      role: user.role,
    };
    result.userPath = `users/${user.id}`;
  }
  return result;
}

function publicMessage(message) {
  if (!message) return null;
  return {
    ...message,
    messagePath: messagePath(message),
    chatPath: `chats/${message.chatId}`,
  };
}

function findChatByIdOrPath(store, value) {
  const id = docId(value);
  return store.chats.find((chat) => chat.id === id || chat.supportChatKey === value);
}

function ensureSupportChatInContext(store, data, auth) {
  const requester = store.users.find((item) => item.id === auth.user.id);
  const targetUserId = docId(data.targetUserDocPath || data.userDocPath);
  const isAdminRequester = requester?.role === "admin";
  const user = isAdminRequester && targetUserId
    ? store.users.find((item) => item.id === targetUserId)
    : requester;
  if (!user) {
    return { success: false, code: "USER_NOT_FOUND", error: "Пользователь не найден" };
  }
  const { chat, adminId, supportChatKey } = ensureSupportChatInStore(store, user);
  return {
    success: true,
    code: "SUPPORT_CHAT_READY",
    chatPath: chatPath(chat),
    adminPath: `users/${adminId}`,
    userPath: `users/${user.id}`,
    supportChatKey,
    supportChatPaths: [chatPath(chat)],
    chat: publicChat(chat),
  };
}

async function ensureSupportChatAsync(data = {}, auth) {
  const authError = requireAuth(auth);
  if (authError) return authError;
  return withStoreAsync(async (store) => ensureSupportChatInContext(store, data, auth));
}

async function getMySupportChatAsync(data = {}, auth) {
  const authError = requireAuth(auth);
  if (authError) return authError;
  return withStoreAsync(async (store) => getMySupportChatInStore(store, data, auth));
}

function getMySupportChatInStore(store, data, auth) {
  const user = store.users.find((item) => item.id === auth.user.id);
  if (!user) {
    return { success: false, code: "USER_NOT_FOUND", error: "Пользователь не найден" };
  }
  const shouldCreate = data.create === true;
  let chat = store.chats?.find((item) => item.userId === user.id) || null;
  if (!chat && shouldCreate) {
    chat = ensureSupportChatInStore(store, user).chat;
  }
  return {
    success: true,
    code: "MY_SUPPORT_CHAT",
    chat: publicChat(chat),
    chatPath: chat ? chatPath(chat) : null,
    supportChatKey: chat?.supportChatKey || user.supportChatKey || null,
    unreadForUser: chat?.unreadForUser || 0,
  };
}

async function sendSupportChatMessageAsync(data = {}, auth) {
  const authError = requireAuth(auth);
  if (authError) return authError;
  const text = normalizeString(data.text);
  const imageUrl = normalizeString(data.imageUrl);
  if (!text && !imageUrl) {
    return { success: false, code: "MESSAGE_EMPTY", error: "Введите сообщение" };
  }

  return withStoreAsync(async (store) => sendSupportChatMessageInStore(store, data, auth, { text, imageUrl }));
}

function sendSupportChatMessageInStore(store, data, auth, { text, imageUrl }) {
  store.chats ||= [];
  store.chatMessages ||= [];
  const user = store.users.find((item) => item.id === auth.user.id);
  if (!user) {
    return { success: false, code: "USER_NOT_FOUND", error: "Пользователь не найден" };
  }
  let chat = findChatByIdOrPath(store, data.chatDocPath);
  if (!chat) {
    chat = ensureSupportChatInStore(store, user).chat;
  }
  if (!chat) {
    return { success: false, code: "CHAT_NOT_FOUND", error: "Чат не найден" };
  }
  const isAdminSender = user.role === "admin";
  if (!isAdminSender && chat.userId !== user.id) {
    return { success: false, code: "CHAT_FORBIDDEN", error: "Нет доступа к чату" };
  }
  const message = {
    id: newId("message"),
    chatId: chat.id,
    userId: user.id,
    userPath: `users/${user.id}`,
    text,
    imageUrl,
    createdAt: new Date().toISOString(),
    readByUser: !isAdminSender,
    readByAdmin: isAdminSender,
  };
  store.chatMessages.push(message);
  chat.lastMessage = text || "Фото";
  chat.lastMessageTime = message.createdAt;
  chat.updatedAt = message.createdAt;
  if (isAdminSender) {
    chat.unreadForUser = (chat.unreadForUser || 0) + 1;
  } else {
    chat.unreadForAdmin = (chat.unreadForAdmin || 0) + 1;
    queueAdminEventInStore(store, "SUPPORT_MESSAGE", "Новое сообщение в поддержке",
      user.displayName || user.phone || "Пользователь MTaxi",
      `support-message:${message.id}`, "adminSupportChats");
  }
  return {
    success: true,
    code: "MESSAGE_SENT",
    chatPath: chatPath(chat),
    messagePath: messagePath(message),
    supportChatKey: chat.supportChatKey,
    supportChatPaths: [chatPath(chat)],
    message: publicMessage(message),
    chat: publicChat(chat),
  };
}

async function markSupportChatReadAsync(data = {}, auth) {
  const authError = requireAuth(auth);
  if (authError) return authError;
  return withStoreAsync(async (store) => markSupportChatReadInStore(store, data, auth));
}

function markSupportChatReadInStore(store, data, auth) {
  const chat = findChatByIdOrPath(store, data.chatDocPath || data.supportChatKey);
  if (!chat) {
    return { success: false, code: "CHAT_NOT_FOUND", error: "Чат не найден" };
  }
  const user = store.users.find((item) => item.id === auth.user.id);
  const isAdminReader = user?.role === "admin";
  if (!isAdminReader && chat.userId !== auth.user.id) {
    return { success: false, code: "CHAT_FORBIDDEN", error: "Нет доступа к чату" };
  }
  for (const message of store.chatMessages || []) {
    if (message.chatId !== chat.id) continue;
    if (isAdminReader) {
      message.readByAdmin = true;
    } else {
      message.readByUser = true;
    }
  }
  if (isAdminReader) {
    chat.unreadForAdmin = 0;
    chat.adminReadAt = new Date().toISOString();
  } else {
    chat.unreadForUser = 0;
    chat.userReadAt = new Date().toISOString();
  }
  chat.updatedAt = new Date().toISOString();
  return {
    success: true,
    code: "CHAT_MARKED_READ",
    chatPath: chatPath(chat),
    supportChatKey: chat.supportChatKey,
    supportChatPaths: [chatPath(chat)],
    chat: publicChat(chat),
  };
}

async function listSupportChatsAsync(data = {}, auth) {
  const authError = requireAdmin(auth);
  if (authError) return authError;
  return withStoreAsync(async (store) => listSupportChatsInStore(store, data));
}

function listSupportChatsInStore(store, data) {
  const chats = [...(store.chats || [])]
    .sort((a, b) => normalizeString(b.updatedAt).localeCompare(normalizeString(a.updatedAt)))
    .slice(0, Math.max(1, Number(data.limit) || 100))
    .map((chat) => publicChatWithUser(store, chat));
  return {
    success: true,
    code: "SUPPORT_CHATS",
    chats,
  };
}

async function getSupportChatMessagesAsync(data = {}, auth) {
  const authError = requireAuth(auth);
  if (authError) return authError;
  return withStoreAsync(async (store) => getSupportChatMessagesInStore(store, data, auth));
}

function getSupportChatMessagesInStore(store, data, auth) {
  const chat = findChatByIdOrPath(store, data.chatDocPath || data.supportChatKey);
  if (!chat) return { success: false, code: "CHAT_NOT_FOUND", error: "Чат не найден" };
  const user = store.users.find((item) => item.id === auth.user.id);
  const isAdminReader = user?.role === "admin";
  if (!isAdminReader && chat.userId !== auth.user.id) {
    return { success: false, code: "CHAT_FORBIDDEN", error: "Нет доступа к чату" };
  }
  const messages = (store.chatMessages || [])
    .filter((message) => message.chatId === chat.id)
    .sort((a, b) => normalizeString(a.createdAt).localeCompare(normalizeString(b.createdAt)))
    .map(publicMessage);
  return {
    success: true,
    code: "SUPPORT_MESSAGES",
    chat: publicChat(chat),
    messages,
  };
}

async function adminSendSupportChatMessageAsync(data = {}, auth) {
  const authError = requireAdmin(auth);
  if (authError) return authError;
  return sendSupportChatMessageAsync(data, auth);
}

function removeSupportChatsFromStore(store, chatsToRemove) {
  const ids = new Set(chatsToRemove.map((chat) => chat.id));
  const beforeChats = [...(store.chats || [])];
  const beforeMessages = [...(store.chatMessages || [])];
  store.chats = beforeChats.filter((chat) => !ids.has(chat.id));
  store.chatMessages = beforeMessages.filter((message) => !ids.has(message.chatId));
  for (const user of store.users || []) {
    if (chatsToRemove.some((chat) => chat.userId === user.id)) {
      delete user.supportChatKey;
      delete user.supportChatPath;
      user.updatedAt = new Date().toISOString();
    }
  }
  return {
    removedChats: beforeChats.length - store.chats.length,
    removedMessages: beforeMessages.length - store.chatMessages.length,
  };
}

async function adminDeleteSupportChatAsync(data = {}, auth) {
  const authError = requireAdmin(auth);
  if (authError) return authError;
  return withStoreAsync(async (store) => adminDeleteSupportChatInStore(store, data, auth));
}

function adminDeleteSupportChatInStore(store, data, auth) {
  const chat = findChatByIdOrPath(store, data.chatDocPath || data.supportChatKey);
  if (!chat) {
    return { success: false, code: "CHAT_NOT_FOUND", error: "Чат не найден" };
  }
  const before = publicChatWithUser(store, chat);
  const result = removeSupportChatsFromStore(store, [chat]);
  addAudit(store, auth, "adminDeleteSupportChat", chatPath(chat), before, null, result);
  return {
    success: true,
    code: "SUPPORT_CHAT_DELETED",
    chatPath: chatPath(chat),
    ...result,
  };
}

async function adminClearSupportChatsAsync(data = {}, auth) {
  const authError = requireAdmin(auth);
  if (authError) return authError;
  return withStoreAsync(async (store) => adminClearSupportChatsInStore(store, auth));
}

function adminClearSupportChatsInStore(store, auth) {
  const chatsToRemove = [...(store.chats || [])];
  const result = removeSupportChatsFromStore(store, chatsToRemove);
  addAudit(store, auth, "adminClearSupportChats", "chats", {
    chatCount: chatsToRemove.length,
    messageCount: result.removedMessages,
  }, null, result);
  return {
    success: true,
    code: "SUPPORT_CHATS_CLEARED",
    ...result,
  };
}

function guestSignature(payload) {
  return crypto.createHmac("sha256", process.env.MTAXI_TOKEN_SECRET || "mtaxi-local-dev-secret")
    .update(`guest-support:${payload}`).digest();
}

function issueGuestSupportTicket(phone) {
  const payload = Buffer.from(JSON.stringify({
    id: newId("guestchat"),
    suffix: phone.slice(-4),
    exp: Date.now() + 24 * 60 * 60 * 1000,
  })).toString("base64url");
  return `${payload}.${guestSignature(payload).toString("base64url")}`;
}

function verifyGuestSupportTicket(value) {
  if (typeof value !== "string" || value.length > 512) return null;
  const [payload, signature, extra] = value.split(".");
  if (!payload || !signature || extra !== undefined) return null;
  const provided = Buffer.from(signature, "base64url");
  const expected = guestSignature(payload);
  if (provided.length !== expected.length || !crypto.timingSafeEqual(provided, expected)) return null;
  try {
    const ticket = JSON.parse(Buffer.from(payload, "base64url").toString());
    return ticket.exp > Date.now() ? ticket : null;
  } catch (_) {
    return null;
  }
}

async function guestSupportAsync(data, action) {
  const ticket = verifyGuestSupportTicket(data.ticket);
  if (!ticket) return { success: false, code: "GUEST_TICKET_EXPIRED", error: "Ссылка на чат недоступна" };
  const text = normalizeString(data.text);
  if (action === "send" && (!text || text.length > 1000)) {
    return { success: false, code: "MESSAGE_INVALID", error: "Введите сообщение до 1000 символов" };
  }
  return withStoreAsync((store) => {
    store.chats ||= [];
    store.chatMessages ||= [];
    let chat = store.chats.find((item) => item.id === ticket.id && item.guest === true);
    if (!chat && action === "open") {
      const admin = store.users.find((user) => user.role === "admin" && !user.blocked);
      if (!admin) return { success: false, code: "SUPPORT_UNAVAILABLE", error: "Поддержка временно недоступна" };
      const now = new Date().toISOString();
      chat = {
        id: ticket.id, supportChatKey: ticket.id, guest: true, guestPhoneSuffix: ticket.suffix,
        userId: null, adminId: admin.id, createdAt: now, updatedAt: now,
        unreadForAdmin: 1, unreadForUser: 0, lastMessage: "Не удалось получить код входа",
        lastMessageTime: now,
      };
      store.chats.push(chat);
      store.chatMessages.push({
        id: newId("message"), chatId: chat.id, userId: null,
        text: chat.lastMessage, createdAt: now, readByUser: true, readByAdmin: false,
      });
      queueAdminEventInStore(store, "LOGIN_SUPPORT_OPENED", "Обращение в поддержку",
        "Пользователь открыл чат после ошибки отправки кода.", `login-support:${chat.id}`, "adminSupportChats");
    }
    if (!chat) return { success: false, code: "CHAT_NOT_FOUND", error: "Чат не найден" };
    if (action === "send") {
      const now = new Date().toISOString();
      store.chatMessages.push({
        id: newId("message"), chatId: chat.id, userId: null,
        text, createdAt: now, readByUser: true, readByAdmin: false,
      });
      chat.lastMessage = text;
      chat.lastMessageTime = now;
      chat.updatedAt = now;
      chat.unreadForAdmin = (chat.unreadForAdmin || 0) + 1;
    }
    const messages = store.chatMessages.filter((message) => message.chatId === chat.id)
      .map((message) => ({ text: message.text, fromSupport: Boolean(message.userId) }));
    return { success: true, messages };
  });
}

module.exports = {
  issueGuestSupportTicket,
  guestSupportAsync,
  ensureSupportChatAsync,
  getMySupportChatAsync,
  sendSupportChatMessageAsync,
  markSupportChatReadAsync,
  listSupportChatsAsync,
  getSupportChatMessagesAsync,
  adminSendSupportChatMessageAsync,
  adminDeleteSupportChatAsync,
  adminClearSupportChatsAsync,
};
