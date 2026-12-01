# Purge de la corbeille (SEQUENCING 1.8) — une fois par jour, ce qui dort à la
# corbeille depuis plus de 30 jours part POUR DE BON. La corbeille est un filet
# de rattrapage, pas une archive : sans purge, « mettre à la corbeille » ne
# supprime jamais rien et la base grossit sans fin. Le délai de 30 jours est
# celui que le plan a commis ; l'écran corbeille l'annonce (ui.corbeille_purge_30j).
#
# `destroy` emporte le sous-arbre (children récursif), le recordable et toutes
# les annexes — y compris notifications, dont les
# FK n'étaient couvertes par AUCUN dependent avant ce job (aucun chemin ne
# détruisait un Recording : l'API destroy fait trash!). Un enfant déjà emporté
# par la cascade de son parent est simplement sauté.
#
# #1381 — UN ÉLÉMENT QUI ÉCHOUE NE FAIT PLUS TOMBER LA PURGE. Du 2026-09-08 au
# 2026-09-23, un seul contact encore inscrit à une formation levait
# `PG::ForeignKeyViolation` à chaque nuit (Sentry TERRANOVA-2026-12) : `perform`
# ne rattrapait rien, si bien que tout ce qui venait après dans le `find_each`
# — et `purge_projects`, jamais atteint — restait à la corbeille, pendant que
# l'écran promettait une purge à 30 jours. Chaque destruction est désormais
# isolée : un échec est RAPPORTÉ (`Rails.error`, donc Sentry, avec le type et
# l'id de l'élément) puis sauté, et la passe continue. On ne chasse pas les
# autres FK fautives une à une : c'est Sentry qui les nommera.
class TrashPurgeJob < ApplicationJob
  queue_as :default

  RETENTION = 30.days

  def perform
    Recording.where(status: "trashed").where(trashed_at: ...RETENTION.ago).find_each do |recording|
      next unless Recording.exists?(recording.id)
      next unless recordable_purgeable?(recording)

      detruire(recording)
    end
    purge_projects
  end

  private

  # #807 — les PROJETS corbeillés partent au MÊME délai que leur contenu : deux
  # rétentions différentes auraient produit l'absurde — un projet purgé dont les
  # documents survivent, ou l'inverse.
  #
  # Une exception, et une seule : un projet qui porte des écritures comptables
  # (dépenses, allocations, recettes) n'est JAMAIS purgé automatiquement. Les
  # détruire fausserait les livres, et `expense_allocations.project_id` est NOT
  # NULL — on ne peut même pas les délier. Ces projets restent à la corbeille,
  # restaurables, et l'Adminland le dit à l'écran plutôt que de laisser croire
  # qu'ils vont disparaître. Supprimer un projet comptable est une décision
  # humaine, pas une tâche de fond.
  def purge_projects
    Project.trashed.where(trashed_at: ...RETENTION.ago).find_each do |project|
      next unless project.purgeable?

      detruire(project)
    end
  end

  # #1381 (ISC-1471) — un recordable qui sait dire qu'il NE DOIT PAS partir
  # (`Contact#purgeable?` : un contact inscrit à une formation) reste à la
  # corbeille, comme un projet comptable. Les autres n'ont pas d'avis : ils
  # partent.
  def recordable_purgeable?(recording)
    recordable = recording.recordable
    !recordable.respond_to?(:purgeable?) || recordable.purgeable?
  end

  # #1381 (ISC-1472) — détruire UN élément, sans que son échec emporte la
  # passe. `destroy` ouvre sa propre transaction : un échec la défait
  # entièrement, l'élément reste intact à la corbeille et sera retenté la nuit
  # suivante — ce qui est juste si le défaut a été corrigé entre-temps, et
  # rapporté de nouveau sinon.
  def detruire(element)
    element.destroy
  rescue StandardError => e
    Rails.error.report(e, handled: true, severity: :error, source: "trash_purge_job",
                          context: { element_type: element.class.name, element_id: element.id,
                                     recordable_type: element.try(:recordable_type) }.compact)
  end
end
