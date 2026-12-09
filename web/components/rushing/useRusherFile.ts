'use client';

/** Loads one rusher's run direction file (rushing/<id>.json) on the client (front-office#340). */
import { useEffect, useState } from 'react';
import { BASE_PATH } from '@/lib/basePath';
import { rusherFilePath, type RusherFile } from '@/lib/rusherLanes';

export interface RusherFileState {
  file: RusherFile | null;
  loading: boolean;
  error: boolean;
}

export function useRusherFile(id: string | null): RusherFileState {
  const [state, setState] = useState<RusherFileState>({ file: null, loading: !!id, error: false });
  useEffect(() => {
    if (!id) {
      setState({ file: null, loading: false, error: false });
      return undefined;
    }
    let cancelled = false;
    setState({ file: null, loading: true, error: false });
    fetch(`${BASE_PATH}/data/${rusherFilePath(id)}`)
      .then((res) => (res.ok ? res.json() : null))
      .catch(() => null)
      .then((v: unknown) => {
        if (cancelled) return;
        const ok = !!v && typeof v === 'object' && Array.isArray((v as RusherFile).lanes);
        setState({ file: ok ? (v as RusherFile) : null, loading: false, error: !ok });
      });
    return () => {
      cancelled = true;
    };
  }, [id]);
  return state;
}
