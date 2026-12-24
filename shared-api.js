"use strict";

window.PatchPartyApi = (() => {
  const config = window.PATCHPARTY_CONFIG || {};
  const url = (config.supabaseUrl || "").replace(/\/+$/, "");
  const key = config.supabaseKey || "";
  let offset = 0;
  function configured() {
    if (!/^https:\/\/[a-z0-9-]+\.supabase\.co$/.test(url) || !key || key.startsWith("sb_secret_")) return false;
    if (key.startsWith("sb_publishable_")) return true;
    try {
      const payload = JSON.parse(atob(key.split(".")[1].replace(/-/g, "+").replace(/_/g, "/")));
      return payload.role === "anon";
    } catch { return false; }
  }
  async function rpc(name, args = {}) {
    if (!configured()) throw new Error("Connect your free Supabase project first. See the setup instructions in the repository.");
    const sentAt = Date.now();
    const response = await fetch(`${url}/rest/v1/rpc/${name}`, {
      method: "POST",
      headers: { apikey: key, "Content-Type": "application/json", ...(key.startsWith("eyJ") ? { Authorization: `Bearer ${key}` } : {}) },
      body: JSON.stringify(args),
      signal: AbortSignal.timeout(15000)
    });
    const data = await response.json().catch(() => ({}));
    if (!response.ok) throw new Error(data.message || data.error || "The shared quiz could not be reached. Please try again.");
    if (data?.error) throw new Error(data.error);
    if (data?.serverNow) offset = Date.parse(data.serverNow) - (sentAt + Date.now()) / 2;
    return data;
  }
  function read(key) {
    try { return localStorage.getItem(key); } catch { return null; }
  }
  function write(key, value) {
    try { localStorage.setItem(key, value); return true; } catch { return false; }
  }
  function memberToken(roundId) { return read(`patchparty-member:${roundId}`); }
  function storeMember(roundId, token) { return write(`patchparty-member:${roundId}`, token); }
  function adminToken() {
    try { return sessionStorage.getItem("patchparty-organizer"); } catch { return null; }
  }
  function storeAdmin(token) {
    try {
      if (token) sessionStorage.setItem("patchparty-organizer", token);
      else sessionStorage.removeItem("patchparty-organizer");
    } catch { /* The in-memory login can still be used by the current page. */ }
  }
  function remaining(endsAt) { return Math.max(0, Math.ceil((Date.parse(endsAt) - (Date.now() + offset)) / 1000)); }
  function clock(seconds) { return `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, "0")}`; }
  function escape(value) { return String(value).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c])); }
  return { configured, rpc, memberToken, storeMember, adminToken, storeAdmin, remaining, clock, escape };
})();
