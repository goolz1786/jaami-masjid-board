'use client';

import { useEffect, useRef, useState } from 'react';
import { FileText } from 'lucide-react';
import { PORTRAIT_POSTER_MAX_PIXELS } from '@/lib/portrait-poster-media';

const MAX_DIMENSION = 2600;

type RenderTask = { cancel: () => void; promise: Promise<void> };

export function PdfPoster({
  src,
  title,
  maxDimension = MAX_DIMENSION,
  className = '',
  onSettled,
}: {
  src: string;
  title: string;
  maxDimension?: number;
  className?: string;
  onSettled?: () => void;
}) {
  const canvasRef = useRef<HTMLCanvasElement | null>(null);
  const [failedSrc, setFailedSrc] = useState<string | null>(null);
  const [renderedSrc, setRenderedSrc] = useState<string | null>(null);

  useEffect(() => {
    let cancelled = false;
    let task: RenderTask | null = null;
    let loadingTask: { destroy: () => Promise<void> } | null = null;
    const targetCanvas = canvasRef.current;
    const cancel = () => {
      cancelled = true;
      try { task?.cancel(); } catch { /* Already completed */ }
      void loadingTask?.destroy().catch(() => undefined);
      loadingTask = null;
    };
    const timeout = window.setTimeout(() => {
      cancel();
      setFailedSrc(src);
      onSettled?.();
    }, 25_000);

    async function render() {
      try {
        const pdfjs = await import('pdfjs-dist');
        const worker = (await import('pdfjs-dist/build/pdf.worker.min.mjs?url'))
          .default as string;
        pdfjs.GlobalWorkerOptions.workerSrc = worker;
        if (cancelled) return;
        const loading = pdfjs.getDocument({
          url: src,
          maxImageSize: PORTRAIT_POSTER_MAX_PIXELS,
          canvasMaxAreaInBytes: 16 * 1024 * 1024,
          stopAtErrors: true,
        });
        loadingTask = loading;
        const document = await loading.promise;
        if (cancelled) return;
        const page = await document.getPage(1);
        const base = page.getViewport({ scale: 1 });
        const scale = Math.min(
          maxDimension / base.width,
          maxDimension / base.height,
          4,
        );
        const viewport = page.getViewport({ scale });
        const canvas = canvasRef.current;
        if (!canvas || cancelled) return;
        canvas.width = Math.floor(viewport.width);
        canvas.height = Math.floor(viewport.height);
        task = page.render({ canvas, viewport });
        await task.promise;
        if (!cancelled) {
          setRenderedSrc(src);
          onSettled?.();
        }
      } catch {
        if (!cancelled) {
          setFailedSrc(src);
          onSettled?.();
        }
      } finally {
        window.clearTimeout(timeout);
        // The canvas keeps its bitmap; do not retain a whole PDF and worker per thumbnail.
        const completed = loadingTask;
        loadingTask = null;
        await completed?.destroy().catch(() => undefined);
      }
    }

    void render();
    return () => {
      window.clearTimeout(timeout);
      cancel();
      if (targetCanvas) {
        targetCanvas.width = 0;
        targetCanvas.height = 0;
      }
    };
  }, [src, maxDimension, onSettled]);

  if (failedSrc === src)
    return (
      <figure
        className={`poster-pdf-fallback ${className}`}
        aria-label={`PDF preview unavailable: ${title}`}
      >
        <FileText />
        <span className={maxDimension < MAX_DIMENSION ? 'sr-only' : ''}>
          {title}
        </span>
      </figure>
    );

  return (
    <canvas
      ref={canvasRef}
      className={`poster-pdf-canvas ${className}`}
      aria-label={`${title} poster`}
      aria-busy={renderedSrc !== src}
    />
  );
}
