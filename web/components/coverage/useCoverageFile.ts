'use client';

/** Loads one coverage defender's file (coverage/<id>.json) on the client (front-office#341). */
import { useEffect, useState } from 'react';
import { BASE_PATH } from '@/lib/basePath';
import { coverageFilePath, type CoverageFile } from '@/lib/coverageDefenders';

export interface CoverageFileState {
  file: CoverageFile | null;
  loading: boolean;
  error: boolean;
}

export function useCoverageFile(id: string | null): CoverageFileState {
  const [state, setState] = useState<CoverageFileState>({ file: null, loading: !!id, error: false });
  useEffect(() => {
    if (!id) {
      setState({ file: null, loading: false, error: false });
      return undefined;
    }
    let cancelled = false;
    setState({ file: null, loading: true, error: false });
    fetch(`${BASE_PATH}/data/${coverageFilePath(id)}`)
      .then((res) => (res.ok ? res.json() : null))
      .catch(() => null)
      .then((v: unknown) => {
        if (cancelled) return;
        const ok = !!v && typeof v === 'object' && !!(v as CoverageFile).figures;
        setState({ file: ok ? (v as CoverageFile) : null, loading: false, error: !ok });
      });
    return () => {
      cancelled = true;
    };
  }, [id]);
  return state;
}
