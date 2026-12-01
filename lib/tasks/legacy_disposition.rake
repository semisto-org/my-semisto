# Gate de disposition legacy (SEQUENCING Phase 10.1, ISC-250).
#
#   bin/rails legacy:disposition_gate
#
# Échoue (exit non nul) si un seul des 158 modèles legacy n'a pas de ligne de
# disposition (migré ✓ / migré-planifié / archive-gel / abandonné) dans
# docs/legacy-disposition.md. Ré-audit optionnel de la liste de modèles :
#
#   LEGACY_MODELS_ROOT=~/code/terranova/app/models bin/rails legacy:disposition_gate
require Rails.root.join("lib", "legacy_disposition_gate")

namespace :legacy do
  desc "Gate ISC-250 : zéro modèle legacy sans disposition (docs/legacy-disposition.md)"
  task disposition_gate: :environment do
    gate = LegacyDispositionGate.new
    summary = gate.verify!
    puts "[legacy:disposition_gate] OK — #{summary[:models]} modèles, " \
         "#{summary[:disposed]} disposés, 0 orphelin."
  rescue RuntimeError => e
    warn "[legacy:disposition_gate] #{e.message}"
    exit 1
  end
end
