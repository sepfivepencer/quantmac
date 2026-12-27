// Read only these five study keys on the old site's origin.
// No network requests. The file may contain private notes. Keep the backup private.
(() => {
  "use strict";
  const origins = ["https://hpcis.me", "https://sepfivepencer.github.io"];
  if (!origins.includes(location.origin) || !/^\/knowledge(\/|$)/.test(location.pathname)) {
    throw new Error("请在曾经学习的 Knowledge 原站页面使用此工具。");
  }
  const keys = [
    "kb.notes.v1",
    "kb.progress.v1",
    "kb.basket.v1",
    "kb.lab.code.v1",
    "kb.lab.draft.v1",
  ];
  const snapshot = {};
  for (const key of keys) {
    const value = localStorage.getItem(key);
    if (value !== null) snapshot[key] = JSON.parse(value);
  }
  const count = Object.keys(snapshot).length;
  if (!count) throw new Error("当前站点和浏览器没有旧记录。请检查个人资料及站点来源。");
  if (!confirm("检测到 " + count + " 类学习记录。仅下载到本机，包含个人笔记和草稿，确认导出？")) return;
  const blob = new Blob([JSON.stringify(snapshot)], { type: "application/json" });
  const url = URL.createObjectURL(blob);
  const link = document.createElement("a");
  link.download = "Knowledge-" + new Date().toISOString().slice(0, 10) + ".json";
  link.href = url;
  link.click();
  setTimeout(() => URL.revokeObjectURL(url), 2000);
})();
