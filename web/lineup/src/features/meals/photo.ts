/**
 * A picked, pasted or dropped image made ready to send (DESIGN §7.10): at most 1600 px on
 * its long side, JPEG at 0.82, as the `data:image/jpeg;base64,…` URL `POST /meals` takes.
 * Without a canvas (jsdom) the file is read as it is.
 */

export const LONG_SIDE = 1600;
export const QUALITY = 0.82;

function readAsDataUrl(file: Blob): Promise<string> {
  return new Promise((resolve, reject) => {
    const reader = new FileReader();
    reader.onload = () => resolve(String(reader.result));
    reader.onerror = () => reject(reader.error ?? new Error('unreadable'));
    reader.readAsDataURL(file);
  });
}

async function resize(file: Blob): Promise<string> {
  const bitmap = await createImageBitmap(file, { imageOrientation: 'from-image' });
  try {
    const scale = Math.min(1, LONG_SIDE / Math.max(bitmap.width, bitmap.height));
    const width = Math.max(1, Math.round(bitmap.width * scale));
    const height = Math.max(1, Math.round(bitmap.height * scale));
    const canvas = document.createElement('canvas');
    canvas.width = width;
    canvas.height = height;
    const context = canvas.getContext('2d');
    if (!context) throw new Error('no canvas');
    context.drawImage(bitmap, 0, 0, width, height);
    return canvas.toDataURL('image/jpeg', QUALITY);
  } finally {
    bitmap.close();
  }
}

/** Tests replace `prepare`; the app uses the canvas when the browser has one. */
export const mealPhoto = {
  async prepare(file: Blob): Promise<string> {
    if (!file.type.startsWith('image/')) throw new Error('not an image');
    if (typeof createImageBitmap !== 'function') return readAsDataUrl(file);
    return resize(file);
  },
};

/** The first image of a paste or a drop. */
export function imageOf(items: DataTransfer | null): File | null {
  if (!items) return null;
  for (const file of Array.from(items.files ?? [])) if (file.type.startsWith('image/')) return file;
  for (const item of Array.from(items.items ?? [])) {
    if (item.kind === 'file' && item.type.startsWith('image/')) {
      const file = item.getAsFile();
      if (file) return file;
    }
  }
  return null;
}
