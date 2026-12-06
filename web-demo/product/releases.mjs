const repository = 'zhangchengzezcz/planora';
const github = 'https://github.com/' + repository;

export function selectReleases(releases) {
  const candidates = { mac: [], windows: [], android: [] };
  for (const release of releases) {
    if (release.draft || release.prerelease) continue;
    const match = /^(windows-v|android-v)?(\d+(?:\.\d+){2,3})$/.exec(release.tag_name);
    if (!match) continue;
    const [, prefix, version] = match;
    const platform = prefix === 'windows-v' ? 'windows' : prefix === 'android-v' ? 'android' : 'mac';
    const filename = platform === 'windows'
      ? `Planora-${version}-Windows-x64-Setup.exe`
      : platform === 'android'
      ? `Planora-${version}-Android.apk`
      : `Planora-${version}-macOS.dmg`;
    const url = github + '/releases/download/' + release.tag_name + '/' + filename;
    const asset = release.assets?.find(a => a.name === filename && a.state === 'uploaded' &&
      a.browser_download_url === url && /^sha256:[a-f0-9]{64}$/.test(a.digest) &&
      Number.isSafeInteger(a.size) && a.size > 0);
    if (asset) candidates[platform].push({
      version, filename, url, bytes: asset.size, checksum: asset.digest.slice(7),
      notes: github + '/releases/tag/' + release.tag_name,
    });
  }
  const compare = (a, b) => {
    const x = a.version.split('.').map(Number), y = b.version.split('.').map(Number);
    for (let i = 0; i < 4; i++) if ((x[i] || 0) !== (y[i] || 0)) return (y[i] || 0) - (x[i] || 0);
    return 0;
  };
  const [mac] = candidates.mac.sort(compare);
  const [windows] = candidates.windows.sort(compare);
  const [android = null] = candidates.android.sort(compare);
  if (!mac || !windows) throw Error('Missing a verified stable GitHub release for macOS or Windows');
  return { mac, windows, android };
}
