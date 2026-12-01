# #822 — la purge du journal de consultation. Chaque personne garde ses
# `RecordingVisit::GARDE` dernières visites ; le reste part.
#
# Un job plutôt qu'une purge en ligne dans `touch_visit` : la visite s'écrit à
# CHAQUE ouverture d'écran de détail, et y accrocher un DELETE ferait payer à
# chaque page une dette qui se règle très bien une fois par nuit.
#
# Job repris de la PR #927 de l'agent nocturne, qui a traité #822 en parallèle.
class RecordingVisitsPurgeJob < ApplicationJob
  queue_as :default

  def perform = RecordingVisit.prune!
end
