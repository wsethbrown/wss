export function addBottlePhoto(row, url) {
  if (!url) return
  const photo = document.createElement("img")
  photo.src = url
  photo.alt = ""
  photo.className = "float-left mr-3 h-14 w-11 rounded-md object-contain"
  photo.addEventListener("error", () => photo.remove(), { once: true })
  row.classList.add("flow-root")
  row.prepend(photo)
}
