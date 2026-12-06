// 運営からのお知らせの投稿・編集（「お知らせ」タブ）
// 書き込めるのは運営者だけ（firestore.rules の announcements）。
// 「通知も送る」を付けて公開すると、サーバー（announcementPush）がアプリに1回だけプッシュ通知を送る。
// 仕様: shared/docs/functions/お知らせ機能仕様書.md
import {
  collection, query, orderBy, limit, getDocs, addDoc, updateDoc, doc, serverTimestamp,
} from "https://www.gstatic.com/firebasejs/10.12.2/firebase-firestore.js";

const KIND_LABELS = { info: "お知らせ", update: "アップデート", issue: "不具合" };
const $ = (id) => document.getElementById(id);
const esc = (s) => String(s ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));

let db = null;
let items = [];
let editingId = null;

export function initAnnouncements(firestore) {
  db = firestore;
  $("an-form").onsubmit = onSubmit;
  $("an-cancel").onclick = resetForm;
  $("an-title").oninput = $("an-body").oninput = updateCounts;
  resetForm();
  load();
}

async function load() {
  $("an-list").innerHTML = '<p class="note">読み込み中…</p>';
  try {
    const snap = await getDocs(query(collection(db, "announcements"), orderBy("createdAt", "desc"), limit(50)));
    items = snap.docs.map((d) => ({ id: d.id, ...d.data() }));
    renderList();
  } catch (e) {
    $("an-list").innerHTML = `<p class="error">読み込めませんでした: ${esc(e.message)}</p>`;
  }
}

function renderList() {
  if (items.length === 0) {
    $("an-list").innerHTML = '<p class="note">まだお知らせはありません。</p>';
    return;
  }
  $("an-list").innerHTML = items.map((a) => {
    const date = a.createdAt?.toDate ? a.createdAt.toDate().toLocaleString("ja-JP", { year: "numeric", month: "numeric", day: "numeric", hour: "2-digit", minute: "2-digit" }) : "";
    const push = a.pushSentAt ? "🔔 通知送信済み" : a.pushError ? `⚠️ 通知の送信に失敗: ${esc(a.pushError)}` : a.sendPush ? "🔔 通知待ち" : "";
    return `<div class="an-item ${a.visible ? "" : "an-hidden"}">
      <div class="an-meta"><span class="an-kind an-${esc(a.kind)}">${esc(KIND_LABELS[a.kind] || a.kind)}</span>
        <span>${esc(date)}</span><span>${a.visible ? "公開中" : "非公開"}</span><span>${push}</span></div>
      <h4>${esc(a.title)}</h4>
      <p class="an-body">${esc(a.body)}</p>
      <div class="an-actions">
        <button class="btn" data-edit="${esc(a.id)}">編集</button>
        <button class="btn" data-toggle="${esc(a.id)}">${a.visible ? "非公開にする" : "公開する"}</button>
      </div>
    </div>`;
  }).join("");
  $("an-list").querySelectorAll("[data-edit]").forEach((b) => { b.onclick = () => startEdit(b.dataset.edit); });
  $("an-list").querySelectorAll("[data-toggle]").forEach((b) => { b.onclick = () => toggleVisible(b.dataset.toggle); });
}

function updateCounts() {
  $("an-title-count").textContent = `${$("an-title").value.length} / 60`;
  $("an-body-count").textContent = `${$("an-body").value.length} / 2000`;
}

function resetForm() {
  editingId = null;
  $("an-form").reset();
  $("an-visible").checked = true;
  $("an-push").checked = false;
  $("an-push").disabled = false;
  $("an-push-note").textContent = "オンにすると、公開したときに通知をオンにしている全員へ1回だけ送ります。";
  $("an-submit").textContent = "投稿する";
  $("an-cancel").hidden = true;
  $("an-form-title").textContent = "新しいお知らせ";
  $("an-status").textContent = "";
  updateCounts();
}

function startEdit(id) {
  const a = items.find((x) => x.id === id);
  if (!a) return;
  editingId = id;
  $("an-kind").value = a.kind;
  $("an-title").value = a.title;
  $("an-body").value = a.body;
  $("an-visible").checked = a.visible === true;
  $("an-push").checked = a.sendPush === true;
  // 通知は1回だけ。送ったあとは付け直せない
  $("an-push").disabled = !!a.pushSentAt;
  $("an-push-note").textContent = a.pushSentAt ? "通知は送信済みです（もう一度は送れません）。" : "オンにすると、公開したときに通知をオンにしている全員へ1回だけ送ります。";
  $("an-submit").textContent = "保存する";
  $("an-cancel").hidden = false;
  $("an-form-title").textContent = "お知らせを編集";
  $("an-status").textContent = "";
  updateCounts();
  $("an-form").scrollIntoView({ behavior: "smooth" });
}

async function onSubmit(e) {
  e.preventDefault();
  const kind = $("an-kind").value;
  const title = $("an-title").value.trim();
  const body = $("an-body").value.trim();
  const visible = $("an-visible").checked;
  const sendPush = $("an-push").checked;
  if (!title) { $("an-status").textContent = "タイトルを入れてください。"; return; }

  const current = editingId ? items.find((x) => x.id === editingId) : null;
  const willPush = visible && sendPush && !(current && current.pushSentAt);
  if (willPush && !window.confirm(`「${title}」を、通知をオンにしている全員に通知します。よろしいですか？`)) return;

  $("an-submit").disabled = true;
  $("an-status").textContent = "保存しています…";
  try {
    if (editingId) {
      await updateDoc(doc(db, "announcements", editingId), { kind, title, body, visible, sendPush, updatedAt: serverTimestamp() });
    } else {
      await addDoc(collection(db, "announcements"), { kind, title, body, visible, sendPush, createdAt: serverTimestamp(), updatedAt: serverTimestamp() });
    }
    resetForm();
    $("an-status").textContent = willPush ? "保存しました。通知は数秒で届きます。" : "保存しました。";
    await load();
  } catch (err) {
    $("an-status").textContent = "保存できませんでした: " + err.message;
  } finally {
    $("an-submit").disabled = false;
  }
}

async function toggleVisible(id) {
  const a = items.find((x) => x.id === id);
  if (!a) return;
  const visible = !a.visible;
  if (visible && a.sendPush && !a.pushSentAt
      && !window.confirm(`公開すると「${a.title}」を通知します。よろしいですか？`)) return;
  try {
    await updateDoc(doc(db, "announcements", id), { visible, updatedAt: serverTimestamp() });
    await load();
  } catch (err) {
    window.alert("変更できませんでした: " + err.message);
  }
}
