# #1092 — LE BALAYAGE des transcriptions dont le worker est mort. Tourne toutes
# les cinq minutes (`config/recurring.yml`), la même cadence que
# `SolidQueue.process_alive_threshold` : c'est le délai au bout duquel la file
# elle-même constate qu'un processus ne bat plus, donc le plus tôt où il y a
# quelque chose de nouveau à apprendre.
#
# ── Pourquoi PAS sur la queue `transcription` ──────────────────────────────────
# Cette queue est verrouillée à une concurrence de 1 et un travail légitime la
# tient des heures. Un ramasseur qui s'y mettrait ferait la queue derrière le
# mort qu'il doit ramasser — et derrière chaque transcription vivante. Il vit
# donc sur la queue par défaut, où il ne coûte rien : le balayage est une
# poignée de requêtes.
class TranscriptionReaperJob < ApplicationJob
  queue_as :default

  def perform
    Transcription::Watchdog.balayer!
  end
end
