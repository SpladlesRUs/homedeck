/// M84: which renderer the Windows runner was asked for.
///
/// Mirrors `RendererChoice` in windows/runner/main.cpp: `--renderer=skia` or
/// `--renderer=impeller` on the command line wins over the
/// `HOMEDECK_RENDERER` environment variable; anything else keeps the
/// engine default (Impeller on ANGLE D3D11). Only traced, so an Ally run
/// can confirm which renderer it exercised.
enum RendererChoice {
  engineDefault('default'),
  impeller('impeller'),
  skia('skia');

  const RendererChoice(this.traceName);

  final String traceName;
}

const kRendererFlag = '--renderer=';
const kRendererEnv = 'HOMEDECK_RENDERER';

RendererChoice rendererChoice(List<String> args, Map<String, String> env) {
  var choice = env[kRendererEnv]?.trim().toLowerCase();
  for (final arg in args) {
    if (arg.startsWith(kRendererFlag)) {
      choice = arg.substring(kRendererFlag.length).trim().toLowerCase();
    }
  }
  return switch (choice) {
    'skia' => RendererChoice.skia,
    'impeller' => RendererChoice.impeller,
    _ => RendererChoice.engineDefault,
  };
}
