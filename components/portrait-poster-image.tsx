'use client';

import { useEffect, useRef, useState } from 'react';
import {
  getPortraitImageDimensions,
  portraitPosterRenderSize,
  PORTRAIT_POSTER_MAX_BYTES,
} from '@/lib/portrait-poster-media';

async function readPosterImage(src: string, signal: AbortSignal) {
  const response = await fetch(src, { signal });
  if (!response.ok || !response.body) throw new Error('Image unavailable');
  const reader = response.body.getReader();
  const chunks: ArrayBuffer[] = [];
  let size = 0;
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      size += value.byteLength;
      if (size > PORTRAIT_POSTER_MAX_BYTES)
        throw new Error('Image file too large');
      chunks.push(new Uint8Array(value).buffer);
    }
  } finally {
    await reader.cancel().catch(() => undefined);
  }
  return new Blob(chunks, { type: response.headers.get('content-type') ?? '' });
}

export function PortraitPosterImage({
  src,
  title,
  onSettled,
}: {
  src: string;
  title: string;
  onSettled?: () => void;
}) {
  const canvasRef = useRef<HTMLCanvasElement>(null);
  const [status, setStatus] = useState<'loading' | 'ready' | 'unavailable'>(
    'loading',
  );

  useEffect(() => {
    const canvas = canvasRef.current;
    if (!canvas) return;
    const controller = new AbortController();
    const { signal } = controller;
    const timeout = window.setTimeout(() => {
      controller.abort();
      setStatus('unavailable');
      onSettled?.();
    }, 25_000);

    async function render(target: HTMLCanvasElement) {
      let bitmap: ImageBitmap | undefined;
      let url: string | undefined;
      try {
        const blob = await readPosterImage(src, signal);
        const header = new Uint8Array(
          await blob.slice(0, 512 * 1024).arrayBuffer(),
        );
        const dimensions =
          getPortraitImageDimensions(header) ??
          getPortraitImageDimensions(new Uint8Array(await blob.arrayBuffer()));
        const targetSize = dimensions && portraitPosterRenderSize(dimensions);
        if (!targetSize) throw new Error('Unsupported image size');
        if (signal.aborted) return;

        let image: CanvasImageSource;
        let size: { width: number; height: number };
        if (typeof createImageBitmap === 'function') {
          // Use the orientation-aware JPEG size so the browser can return a
          // smaller bitmap before drawing. Other formats keep native orientation.
          const jpeg = header[0] === 0xff && header[1] === 0xd8;
          bitmap = jpeg
            ? await createImageBitmap(blob, {
                imageOrientation: 'from-image',
                resizeWidth: targetSize.width,
                resizeHeight: targetSize.height,
                resizeQuality: 'high',
              })
            : await createImageBitmap(blob);
          image = size = bitmap;
        } else {
          const legacyImage = new Image();
          const imageUrl = URL.createObjectURL(blob);
          url = imageUrl;
          let abortImage: (() => void) | undefined;
          try {
            await new Promise<void>((resolve, reject) => {
              abortImage = () => {
                legacyImage.removeAttribute('src');
                reject(new Error('Image load cancelled'));
              };
              signal.addEventListener('abort', abortImage, { once: true });
              legacyImage.onload = () => resolve();
              legacyImage.onerror = () =>
                reject(new Error('Image decode failed'));
              legacyImage.src = imageUrl;
            });
          } finally {
            if (abortImage) signal.removeEventListener('abort', abortImage);
            legacyImage.onload = legacyImage.onerror = null;
          }
          image = legacyImage;
          size = {
            width: legacyImage.naturalWidth,
            height: legacyImage.naturalHeight,
          };
        }
        if (signal.aborted) return;
        const output = portraitPosterRenderSize(size);
        if (!output) throw new Error('Unsupported image size');
        target.width = output.width;
        target.height = output.height;
        const context = target.getContext('2d');
        if (!context) throw new Error('Canvas unavailable');
        context.drawImage(image, 0, 0, output.width, output.height);
        setStatus('ready');
        onSettled?.();
      } catch {
        if (!signal.aborted) {
          setStatus('unavailable');
          onSettled?.();
        }
      } finally {
        window.clearTimeout(timeout);
        bitmap?.close();
        if (url) URL.revokeObjectURL(url);
      }
    }

    void render(canvas);
    return () => {
      controller.abort();
      window.clearTimeout(timeout);
      canvas.width = 0;
      canvas.height = 0;
    };
  }, [src, onSettled]);

  if (status === 'unavailable') {
    return (
      <div className="poster-pdf-fallback">Poster could not be displayed</div>
    );
  }
  return (
    <canvas
      ref={canvasRef}
      aria-label={title}
      aria-busy={status === 'loading'}
      width={0}
      height={0}
    >
      {title}
    </canvas>
  );
}
