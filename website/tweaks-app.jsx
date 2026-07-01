// Cormac website tweaks — applies accent + density.
// Defaults live in index.html (window.TWEAK_DEFAULTS) so the EDITMODE markers
// stay in the root file as the host expects.

function TweaksApp() {
  const [t, setTweak] = useTweaks(window.TWEAK_DEFAULTS);

  React.useEffect(() => {
    document.documentElement.style.setProperty('--accent', t.accent);
    // soft accent = same hue, ~30% alpha — used for glow + badges
    document.documentElement.style.setProperty('--accent-soft', t.accent + '33');
    document.documentElement.setAttribute('data-density', t.density);
  }, [t.accent, t.density]);

  return (
    <TweaksPanel title="Tweaks">
      <TweakSection label="Theme" />
      <TweakColor
        label="Accent"
        value={t.accent}
        onChange={(v) => setTweak('accent', v)}
        options={['#7cc4d6', '#d6a86a', '#a0d68a', '#c994e0', '#e08383']}
      />
      <TweakRadio
        label="Density"
        value={t.density}
        onChange={(v) => setTweak('density', v)}
        options={[
          { value: 'cozy', label: 'Cozy' },
          { value: 'compact', label: 'Compact' },
        ]}
      />
    </TweaksPanel>
  );
}

ReactDOM.createRoot(document.getElementById('tweaks-root')).render(<TweaksApp />);
