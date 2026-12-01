# Le Playbook de Semisto (2026-10-24, Michael) — le manuel de celles et ceux qui
# travaillent chez Semisto : vision, opérationnel, stratégie, gouvernance.
#
# Chapitres et pages sont deux recordables de la spine (`PlaybookChapter`,
# `PlaybookPage`), rangés dans le QG du hub comme les Contacts : commentaires,
# abonnements, activité, recherche et corbeille sont hérités, rien n'est
# réécrit ici. Ce module ne dit que QUI peut quoi.
#
#   lire       — tout membre de l'équipe du hub (une adhésion au hub) ;
#   gérer      — les admins du hub : chapitres, co-auteurs, corbeille ;
#   écrire     — un admin, ou un co-auteur du chapitre (ajouter, modifier,
#                supprimer les pages de CE chapitre).
#
# Une page en brouillon ou « à valider » n'est montrée qu'à qui peut l'écrire.
module Playbook
  def self.bucket_for(hub) = hub&.hq_project

  def self.lecteur?(user, hub)
    user.present? && hub.present? && user.memberships.exists?(hub: hub)
  end

  def self.gestionnaire?(user, hub)
    user.present? && hub.present? && user.memberships.exists?(hub: hub, role: "admin")
  end

  # Les recordings du Playbook d'un hub — tous statuts de spine confondus.
  def self.recordings(hub, type)
    bucket = bucket_for(hub)
    return Recording.none unless bucket

    Recording.where(bucket: bucket, recordable_type: type)
  end

  def self.chapitres(hub)
    recordings(hub, "PlaybookChapter").active
      .joins("INNER JOIN playbook_chapters ON playbook_chapters.id = recordings.recordable_id")
      .preload(:recordable)
      .order("playbook_chapters.position ASC, recordings.id ASC")
  end
end
