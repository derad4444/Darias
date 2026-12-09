// 運営からのお知らせの投稿・編集・削除（「お知らせ」タブ）
// 書き込めるのは運営者だけ（firestore.rules・storage.rules の announcements）。
// 画像（サムネイル・本文の画像）は縮めてから Storage の announcements/{id}/ に置き、URL を文書に書く。
// 「通知も送る」を付けて公開すると、サーバー（announcementPush）がアプリに1回だけプッシュ通知を送る。
// 仕様: shared/docs/functions/お知らせ機能仕様書.md
import {
  collection, query, orderBy, limit, getDocs, setDoc, updateDoc, deleteDoc, doc, serverTimestamp,
} from "https://www.gstatic.com/firebasejs/10.12.2/firebase-firestore.js";
import {
  getStorage, ref, uploadBytes, getDownloadURL, deleteObject,
} from "https://www.gstatic.com/firebasejs/10.12.2/firebase-storage.js";

const KIND_LABELS = { info: "お知らせ", update: "アップデート", issue: "不具合" };
const MAX_IMAGES = 6;
// サムネイルは一覧のカードの上と本文の上に横長で大きく出す。横3:縦1に中央で切り抜いて 1200×400 にする
// （アプリの kAnnouncementThumbAspect と同じ比率）
const THUMB_W = 1200;
const THUMB_H = 400;
// 本文の画像は長い辺をこの大きさまで縮める
const IMAGE_SIZE = 1600;
// 本文の中の画像の場所の印（アプリの kAnnouncementImageToken と同じ形）
const TOKEN = /\[画像(\d+)\]/g;
const PUSH_NOTE = "オンにすると、公開したときに通知をオンにしている全員へ1回だけ送ります。";

const $ = (id) => document.getElementById(id);
const esc = (s) => String(s ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));

let db = null;
let storage = null;
let items = [];
let editingId = null;
// 編集中の画像。保存済みは {url, path}、これから上げるものは {blob, preview}
let thumb = null;
let images = [];
// 保存前の画像（消したら Storage からも消す）
let originalPaths = [];
// 本文の最後のカーソル位置（画像を選ぶボタンを押すとカーソルが外れるため）
let lastCaret = null;

export function initAnnouncements(app, firestore) {
  db = firestore;
  storage = getStorage(app);
  $("an-form").onsubmit = onSubmit;
  $("an-cancel").onclick = resetForm;
  $("an-title").oninput = $("an-body").oninput = updateCounts;
  $("an-thumb-input").onchange = async (e) => {
    const f = e.target.files[0];
    e.target.value = "";
    if (!f) return;
    thumb = await prepare(f, { cropW: THUMB_W, cropH: THUMB_H });
    renderImages();
  };
  $("an-images-input").onchange = async (e) => {
    const files = [...e.target.files];
    e.target.value = "";
    // 本文のカーソルの位置に [画像N] を入れる（カーソルが無ければ最後）
    const body = $("an-body");
    let pos = lastCaret ?? body.value.length;
    for (const f of files) {
      if (images.length >= MAX_IMAGES) break;
      images.push(await prepare(f, { max: IMAGE_SIZE }));
      const token = `\n[画像${images.length}]\n`;
      body.value = body.value.slice(0, pos) + token + body.value.slice(pos);
      pos += token.length;
    }
    lastCaret = pos;
    updateCounts();
    renderImages();
  };
  // 画像を選ぶボタンを押すと本文のカーソルが外れるので、最後の位置を覚えておく
  $("an-body").onblur = () => { lastCaret = $("an-body").selectionStart; };
  resetForm();
  load();
}

// ───────── 画像 ─────────

/**
 * 画像を JPEG にする（Storage と通信量を小さくするため）
 * {max}: 長い辺を max ピクセルまで縮める / {cropW, cropH}: その縦横比に中央で切り抜いてその大きさにする
 */
async function prepare(file, { max, cropW, cropH }) {
  const bmp = await createImageBitmap(file);
  let sx = 0, sy = 0, sw = bmp.width, sh = bmp.height, w, h;
  if (cropW) {
    const ratio = cropW / cropH;
    if (sw / sh > ratio) { sw = sh * ratio; sx = (bmp.width - sw) / 2; } else { sh = sw / ratio; sy = (bmp.height - sh) / 2; }
    const scale = Math.min(1, cropW / sw);
    w = Math.round(sw * scale); h = Math.round(sh * scale);
  } else {
    const scale = Math.min(1, max / Math.max(sw, sh));
    w = Math.round(sw * scale); h = Math.round(sh * scale);
  }
  const canvas = document.createElement("canvas");
  canvas.width = w;
  canvas.height = h;
  const ctx = canvas.getContext("2d");
  ctx.fillStyle = "#fff"; // 透明な部分は白にする（JPEG は透明を持てない）
  ctx.fillRect(0, 0, w, h);
  ctx.drawImage(bmp, sx, sy, sw, sh, 0, 0, w, h);
  const blob = await new Promise((r) => canvas.toBlob(r, "image/jpeg", 0.85));
  return { blob, preview: URL.createObjectURL(blob) };
}

function renderImages() {
  $("an-thumb-preview").innerHTML = thumb
    ? `<div class="an-img"><img src="${esc(thumb.url || thumb.preview)}" alt="サムネイル"><button type="button" class="an-img-del" data-thumb aria-label="サムネイルを外す">×</button></div>`
    : "";
  $("an-images-preview").innerHTML = images.map((im, i) =>
    `<div class="an-img"><img src="${esc(im.url || im.preview)}" alt="画像${i + 1}"><span class="an-img-no">画像${i + 1}</span><button type="button" class="an-img-del" data-image="${i}" aria-label="画像${i + 1}を外す">×</button></div>`).join("");
  $("an-images-count").textContent = `${images.length} / ${MAX_IMAGES}`;
  $("an-images-input").disabled = images.length >= MAX_IMAGES;
  $("an-thumb-preview").querySelectorAll("[data-thumb]").forEach((b) => { b.onclick = () => { thumb = null; renderImages(); }; });
  $("an-images-preview").querySelectorAll("[data-image]").forEach((b) => {
    b.onclick = () => { removeImage(Number(b.dataset.image)); };
  });
}

/** 本文の画像を外す。本文のその印を消し、後ろの画像の番号を1つずつ詰める */
function removeImage(index) {
  images.splice(index, 1);
  const body = $("an-body");
  body.value = body.value
      .replace(TOKEN, (m, n) => {
        const k = Number(n) - 1;
        if (k === index) return "";
        return k > index ? `[画像${k}]` : m;
      })
      .replace(/\n{3,}/g, "\n\n");
  updateCounts();
  renderImages();
}

/** まだ上げていない画像を Storage に上げて {url, path} にする */
async function upload(id, im, name) {
  if (im.url) return { url: im.url, path: im.path };
  const path = `announcements/${id}/${Date.now()}_${name}.jpg`;
  const r = ref(storage, path);
  await uploadBytes(r, im.blob, { contentType: "image/jpeg" });
  return { url: await getDownloadURL(r), path };
}

async function removeFiles(paths) {
  await Promise.all(paths.map((p) => deleteObject(ref(storage, p)).catch(() => { /* 既に無いときは気にしない */ })));
}

const pathsOf = (a) => [a.thumbnail?.path, ...(a.images || []).map((x) => x.path)].filter(Boolean);

// ───────── 一覧 ─────────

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
    const imgCount = (a.images || []).length;
    return `<div class="an-item ${a.visible ? "" : "an-hidden"}">
      ${a.thumbnail?.url ? `<img class="an-item-thumb" src="${esc(a.thumbnail.url)}" alt="">` : ""}
      <div class="an-item-main">
        <div class="an-meta"><span class="an-kind an-${esc(a.kind)}">${esc(KIND_LABELS[a.kind] || a.kind)}</span>
          <span>${esc(date)}</span><span>${a.visible ? "公開中" : "非公開"}</span><span>${push}</span>${a.popup ? "<span>💬 開いたときに表示</span>" : ""}${imgCount ? `<span>🖼 ${imgCount}枚</span>` : ""}</div>
        <h4>${esc(a.title)}</h4>
        <p class="an-body">${esc(a.body)}</p>
        <div class="an-actions">
          <button class="btn" data-edit="${esc(a.id)}">編集</button>
          <button class="btn" data-toggle="${esc(a.id)}">${a.visible ? "非公開にする" : "公開する"}</button>
          <button class="btn danger" data-delete="${esc(a.id)}">削除</button>
        </div>
      </div>
    </div>`;
  }).join("");
  $("an-list").querySelectorAll("[data-edit]").forEach((b) => { b.onclick = () => startEdit(b.dataset.edit); });
  $("an-list").querySelectorAll("[data-toggle]").forEach((b) => { b.onclick = () => toggleVisible(b.dataset.toggle); });
  $("an-list").querySelectorAll("[data-delete]").forEach((b) => { b.onclick = () => remove(b.dataset.delete); });
}

// ───────── フォーム ─────────

function updateCounts() {
  $("an-title-count").textContent = `${$("an-title").value.length} / 60`;
  $("an-body-count").textContent = `${$("an-body").value.length} / 2000`;
}

function resetForm() {
  editingId = null;
  thumb = null;
  images = [];
  originalPaths = [];
  lastCaret = null;
  $("an-form").reset();
  $("an-visible").checked = true;
  $("an-popup").checked = false;
  $("an-push").checked = false;
  $("an-push").disabled = false;
  $("an-push-note").textContent = PUSH_NOTE;
  $("an-submit").textContent = "投稿する";
  $("an-cancel").hidden = true;
  $("an-form-title").textContent = "新しいお知らせ";
  $("an-status").textContent = "";
  updateCounts();
  renderImages();
}

function startEdit(id) {
  const a = items.find((x) => x.id === id);
  if (!a) return;
  editingId = id;
  $("an-kind").value = a.kind;
  $("an-title").value = a.title;
  $("an-body").value = a.body;
  $("an-visible").checked = a.visible === true;
  $("an-popup").checked = a.popup === true;
  $("an-push").checked = a.sendPush === true;
  // 通知は1回だけ。送ったあとは付け直せない
  $("an-push").disabled = !!a.pushSentAt;
  $("an-push-note").textContent = a.pushSentAt ? "通知は送信済みです（もう一度は送れません）。" : PUSH_NOTE;
  thumb = a.thumbnail ? { ...a.thumbnail } : null;
  images = (a.images || []).map((x) => ({ ...x }));
  originalPaths = pathsOf(a);
  lastCaret = null;
  $("an-submit").textContent = "保存する";
  $("an-cancel").hidden = false;
  $("an-form-title").textContent = "お知らせを編集";
  $("an-status").textContent = "";
  updateCounts();
  renderImages();
  $("an-form").scrollIntoView({ behavior: "smooth" });
}

async function onSubmit(e) {
  e.preventDefault();
  const kind = $("an-kind").value;
  const title = $("an-title").value.trim();
  const body = $("an-body").value.trim();
  const visible = $("an-visible").checked;
  const sendPush = $("an-push").checked;
  const popup = $("an-popup").checked;
  if (!title) { $("an-status").textContent = "タイトルを入れてください。"; return; }

  const current = editingId ? items.find((x) => x.id === editingId) : null;
  const willPush = visible && sendPush && !(current && current.pushSentAt);
  if (willPush && !window.confirm(`「${title}」を、通知をオンにしている全員に通知します。よろしいですか？`)) return;

  $("an-submit").disabled = true;
  $("an-status").textContent = "保存しています…";
  try {
    // 新規は先にIDを決めて、画像をそのIDのフォルダに置く
    const docRef = editingId ? doc(db, "announcements", editingId) : doc(collection(db, "announcements"));
    const savedThumb = thumb ? await upload(docRef.id, thumb, "thumb") : null;
    const savedImages = [];
    for (let i = 0; i < images.length; i++) savedImages.push(await upload(docRef.id, images[i], `image${i + 1}`));
    const data = { kind, title, body, visible, sendPush, popup, thumbnail: savedThumb, images: savedImages, updatedAt: serverTimestamp() };
    if (editingId) {
      await updateDoc(docRef, data);
    } else {
      await setDoc(docRef, { ...data, createdAt: serverTimestamp() });
    }
    // 編集で外した画像は Storage からも消す
    const kept = new Set(pathsOf({ thumbnail: savedThumb, images: savedImages }));
    await removeFiles(originalPaths.filter((p) => !kept.has(p)));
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

async function remove(id) {
  const a = items.find((x) => x.id === id);
  if (!a) return;
  if (!window.confirm(`「${a.title}」を削除します。アプリからも消え、元に戻せません。よろしいですか？`)) return;
  try {
    await deleteDoc(doc(db, "announcements", id));
    await removeFiles(pathsOf(a));
    if (editingId === id) resetForm();
    await load();
  } catch (err) {
    window.alert("削除できませんでした: " + err.message);
  }
}
