import { useCallback, useEffect, useState } from 'react';

/** Light/dark theme: the `.dark` class on <html>, persisted in localStorage. */
export function useTheme() {
  const [dark, setDark] = useState(() => document.documentElement.classList.contains('dark'));
  useEffect(() => {
    document.documentElement.classList.toggle('dark', dark);
    try { localStorage.setItem('pharmatrack.theme', dark ? 'dark' : 'light'); } catch { /* storage unavailable */ }
  }, [dark]);
  const toggle = useCallback(() => setDark((d) => !d), []);
  return [dark, toggle];
}
