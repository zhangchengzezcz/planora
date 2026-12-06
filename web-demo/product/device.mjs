/**
 * Detect visitor platform key from navigator hints without making false claims for unknown OSes.
 * Returns 'mac' | 'windows' | 'android' | 'ios' | 'ipados' | null.
 */
export function detectPlatformKey({
  userAgent = '',
  platform = '',
  maxTouchPoints = 0,
  uaDataPlatform = '',
} = {}) {
  const ua = String(userAgent || '');
  const plat = String(platform || '');
  const uaPlat = String(uaDataPlatform || '');
  const combined = `${ua} ${plat} ${uaPlat}`;

  if (/iPad/i.test(ua)) {
    return 'ipados';
  }
  if (/iPhone|iPod/i.test(ua)) {
    return 'ios';
  }
  if ((/Mac/i.test(plat) || /Mac/i.test(ua)) && Number(maxTouchPoints) > 1) {
    return 'ipados';
  }
  if (/Android/i.test(ua) || /Android/i.test(uaPlat)) {
    return 'android';
  }
  if (/Windows|Win32|Win64/i.test(combined)) {
    return 'windows';
  }
  if (/Mac/i.test(combined)) {
    return 'mac';
  }
  return null;
}
