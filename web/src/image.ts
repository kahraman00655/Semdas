import { AppError } from './errors';

// Fotoğrafı küçültüp yeniden kodlar. Yeniden kodlama, dosyanın içindeki
// GPS konumunu ve diğer gizli bilgileri (EXIF) da siler.
export async function prepare(file: Blob, max = 1280, quality = 0.84): Promise<Blob> {
  let bmp: ImageBitmap;
  try { bmp = await createImageBitmap(file, { imageOrientation: 'from-image' }); } catch { throw new AppError('image'); }
  const k = Math.min(1, max / Math.max(bmp.width, bmp.height));
  const c = document.createElement('canvas');
  c.width = Math.round(bmp.width * k); c.height = Math.round(bmp.height * k);
  const g = c.getContext('2d')!;
  g.fillStyle = '#fff'; g.fillRect(0, 0, c.width, c.height);
  g.drawImage(bmp, 0, 0, c.width, c.height); bmp.close();
  return new Promise((ok, no) => c.toBlob((b) => (b ? ok(b) : no(new AppError('image'))), 'image/jpeg', quality));
}
