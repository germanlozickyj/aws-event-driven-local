// Floci demo — browser side.

"use strict";

const POLL_INTERVAL_MS = 1500;
const POLL_TIMEOUT_MS = 30000;

const dropzone = document.getElementById("dropzone");
const fileInput = document.getElementById("file-input");
const fileList = document.getElementById("file-list");
const emptyState = document.getElementById("empty-state");
const resultsCount = document.getElementById("results-count");
const rowTemplate = document.getElementById("file-row-template");

let uploadCount = 0;

// ── Helpers ────────────────────────────────────────────────────────────
function formatBytes(bytes) {
  if (bytes < 1024) return `${bytes} B`;
  const units = ["KB", "MB", "GB"];
  let value = bytes / 1024;
  let unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit += 1;
  }
  return `${value.toFixed(value < 10 ? 1 : 0)} ${units[unit]}`;
}

function formatTimestamp(iso) {
  const date = new Date(iso);
  if (Number.isNaN(date.getTime())) return iso;
  return date.toLocaleTimeString([], {
    hour: "2-digit",
    minute: "2-digit",
    second: "2-digit",
  });
}

function refreshCount() {
  emptyState.classList.toggle("is-hidden", uploadCount > 0);
  resultsCount.textContent =
    uploadCount === 1 ? "1 file" : `${uploadCount} files`;
}

const IMAGE_EXT_RE = /\.(png|jpe?g|gif|webp|svg|avif|bmp|ico)$/i;

function showThumbnail(row, src) {
  const img = row.querySelector(".file-thumb-img");
  if (!img || !src) return;
  img.addEventListener("error", () => img.removeAttribute("src"), { once: true });
  img.addEventListener(
    "load",
    () => {
      if (img.src.startsWith("blob:")) URL.revokeObjectURL(img.src);
    },
    { once: true },
  );
  img.src = src;
}

// ── Row rendering ──────────────────────────────────────────────────────
function createRow(file) {
  const row = rowTemplate.content.firstElementChild.cloneNode(true);
  row.querySelector(".file-name").textContent = file.name;
  row.querySelector(".file-size").textContent = formatBytes(file.size);
  fileList.prepend(row);

  if (file.type && file.type.startsWith("image/")) {
    showThumbnail(row, URL.createObjectURL(file));
  } else if (IMAGE_EXT_RE.test(file.name)) {
    showThumbnail(row, URL.createObjectURL(file));
  }

  uploadCount += 1;
  refreshCount();
  return row;
}

function setRowStatus(row, status, { time, note } = {}) {
  row.dataset.status = status;
  row.querySelector(".badge-label").textContent = status;

  const timeEl = row.querySelector(".file-time");
  if (note) {
    timeEl.textContent = note;
  } else if (time) {
    timeEl.textContent = `processed ${formatTimestamp(time)}`;
  }
}

// ── History (rendered on page load from DynamoDB) ──────────────────────
function originalFilename(key) {
  return key.replace(/^[0-9a-f]{8}-/, "");
}

function addHistoryRow(item) {
  const row = rowTemplate.content.firstElementChild.cloneNode(true);
  row.querySelector(".file-name").textContent = originalFilename(item.key);
  row.querySelector(".file-size").textContent = formatBytes(item.size || 0);
  fileList.appendChild(row);
  setRowStatus(row, "DONE", { time: item.processed_at });
  if (item.url && IMAGE_EXT_RE.test(item.key)) {
    showThumbnail(row, item.url);
  }
  uploadCount += 1;
  refreshCount();
}

async function loadHistory() {
  try {
    const res = await fetch("/uploads");
    if (!res.ok) return;
    const { items = [] } = await res.json();
    for (const item of items) addHistoryRow(item);
  } catch (err) {
    console.warn("could not load upload history:", err);
  }
}

// ── Status polling ─────────────────────────────────────────────────────
function pollStatus(key, row) {
  const startedAt = Date.now();

  const tick = async () => {
    if (Date.now() - startedAt > POLL_TIMEOUT_MS) {
      setRowStatus(row, "TIMEOUT", { note: "no result after 30s" });
      return;
    }

    try {
      const res = await fetch(`/status/${encodeURIComponent(key)}`);
      if (res.ok) {
        const data = await res.json();
        if (data.status === "DONE") {
          setRowStatus(row, "DONE", { time: data.processed_at });
          return;
        }
      }
    } catch (err) {
      console.warn("status poll failed, retrying:", err);
    }

    setTimeout(tick, POLL_INTERVAL_MS);
  };

  setTimeout(tick, POLL_INTERVAL_MS);
}

async function uploadFile(file) {
  const contentType = file.type || "application/octet-stream";
  const row = createRow(file);

  let presigned;
  try {
    const res = await fetch("/presign", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ filename: file.name, content_type: contentType }),
    });
    if (!res.ok) throw new Error(`presign returned ${res.status}`);
    presigned = await res.json();
  } catch (err) {
    console.error("presign failed:", err);
    setRowStatus(row, "ERROR", { note: "could not get presigned URL" });
    return;
  }

  try {
    const res = await fetch(presigned.url, {
      method: "PUT",
      headers: { "Content-Type": contentType },
      body: file,
    });
    if (!res.ok) throw new Error(`S3 PUT returned ${res.status}`);
  } catch (err) {
    console.error("upload failed:", err);
    setRowStatus(row, "ERROR", { note: "upload to S3 failed (check CORS)" });
    return;
  }

  pollStatus(presigned.key, row);
}

function handleFiles(files) {
  for (const file of files) {
    uploadFile(file);
  }
}

function setupDropzone() {
  dropzone.addEventListener("click", () => fileInput.click());

  dropzone.addEventListener("keydown", (event) => {
    if (event.key === "Enter" || event.key === " ") {
      event.preventDefault();
      fileInput.click();
    }
  });

  fileInput.addEventListener("change", () => {
    if (fileInput.files.length) handleFiles(fileInput.files);
    fileInput.value = "";
  });

  ["dragenter", "dragover"].forEach((name) => {
    dropzone.addEventListener(name, (event) => {
      event.preventDefault();
      dropzone.classList.add("is-dragging");
    });
  });

  ["dragleave", "drop"].forEach((name) => {
    dropzone.addEventListener(name, (event) => {
      event.preventDefault();
      dropzone.classList.remove("is-dragging");
    });
  });

  dropzone.addEventListener("drop", (event) => {
    const files = event.dataTransfer?.files;
    if (files && files.length) handleFiles(files);
  });
}

setupDropzone();
refreshCount();
loadHistory();
