'use client';

import { useEffect, useMemo, useRef, useState } from 'react';
import { nextCarouselIndex } from '@/lib/carousel';

export function useIndependentCarousel<
  T extends { id: string | number; displayDuration?: number },
>(
  items: T[],
  defaultDuration: number,
  staggerMs = 0,
  isReady?: (item: T) => boolean,
): T | undefined {
  const [index, setIndex] = useState(0);
  const firstCycle = useRef(true);
  const itemsRef = useRef(items);
  itemsRef.current = items;
  const signature = useMemo(
    () => items.map((item) => item.id).join('|'),
    [items],
  );

  useEffect(() => {
    const currentItems = itemsRef.current;
    if (!currentItems.length) return;
    if (index >= currentItems.length) setIndex(0);
    const item = currentItems[index % currentItems.length];
    // A slow portrait poster should get its full slot after loading, with
    // an escape timer in case an external image never signals completion.
    if (isReady && !isReady(item)) {
      const timeout = window.setTimeout(
        () => setIndex((current) => nextCarouselIndex(current, currentItems.length)),
        30_000,
      );
      return () => window.clearTimeout(timeout);
    }
    const delay = firstCycle.current
      ? staggerMs + Math.max(5, item.displayDuration ?? defaultDuration) * 1000
      : Math.max(5, item.displayDuration ?? defaultDuration) * 1000;
    firstCycle.current = false;
    const timer = window.setTimeout(
      () =>
        setIndex((current) => nextCarouselIndex(current, currentItems.length)),
      delay,
    );
    return () => window.clearTimeout(timer);
  }, [defaultDuration, index, signature, staggerMs, isReady]);

  return items.length ? items[index % items.length] : undefined;
}
