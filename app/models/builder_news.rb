# ISC-1160 (#1184) — LES NOUVEAUTÉS, ET LE POINT QUI LES ANNONCE.
#
# Le fil de ce qui a été livré, plus récent en tête. C'est la contrepartie du
# dépôt : on a demandé quelque chose, on doit pouvoir lire que c'est arrivé sans
# aller le chercher.
#
# LE POINT EST UN COMPTE DÉRIVÉ, jamais un compteur tenu à la main : le nombre de
# demandes livrées depuis `users.builder_news_seen_at`. Un compteur incrémenté
# aurait menti le jour où une livraison est rouverte ; une date ne peut pas.
#
# Le compte tourne sur CHAQUE page (le badge vit dans le sélecteur d'apps) : il
# passe donc par `Project.builder_id` — l'identifiant mémorisé — et jamais par
# `Project.builder`, qui CRÉE le projet s'il manque. Créer un projet pendant le
# rendu d'un en-tête serait une écriture par page vue.
class BuilderNews
  # Au-delà, le badge dit « 9+ » : le nombre exact n'aide plus à décider, et
  # compter au-delà coûterait pour rien.
  BADGE_CAP = 9

  # Les demandes livrées, telles que l'écran et l'API les lisent. `scope` vient
  # de `Recording.visible_to` : cet objet RÉTRÉCIT, il n'ouvre pas.
  def self.delivered(scope:, since: nil)
    relation = scope.active
                    .where(recordable_type: "BuilderRequest")
                    .joins("INNER JOIN builder_requests ON builder_requests.id = recordings.recordable_id")
                    .where(builder_requests: { status: "delivered" })
    relation = relation.where("builder_requests.delivered_at > ?", since) if since
    relation.includes(:creator, recordable: :tags)
            .order(Arel.sql("builder_requests.delivered_at DESC NULLS LAST, recordings.created_at DESC"))
  end

  # Groupées PAR JOUR de livraison, du plus récent au plus ancien. Le groupement
  # se fait ici et pas dans la vue : une vue qui regroupe est une vue qu'on ne
  # peut pas tester sans navigateur.
  def self.by_day(recordings)
    recordings.group_by { |recording| recording.recordable.delivered_at&.to_date }
              .reject { |jour, _| jour.nil? }
              .sort_by { |jour, _| jour }.reverse
  end

  # Le point. Zéro quand il n'y a rien de neuf — et l'absence est ce qui compte :
  # un badge « 0 » est un badge qui crie pour rien.
  def self.unseen_count(user)
    return 0 if user.nil?

    bucket = Project.builder_id
    return 0 if bucket.blank?

    relation = Recording.active
                        .where(bucket_id: bucket, recordable_type: "BuilderRequest")
                        .joins("INNER JOIN builder_requests ON builder_requests.id = recordings.recordable_id")
                        .where(builder_requests: { status: "delivered" })
    relation = relation.where("builder_requests.delivered_at > ?", user.builder_news_seen_at) if user.builder_news_seen_at
    # Borné à CAP + 1 : au-delà on affiche « 9+ », donc compter plus loin serait
    # du travail dont personne ne lit le résultat.
    relation.limit(BADGE_CAP + 1).count
  end

  def self.badge_label(count)
    count > BADGE_CAP ? "#{BADGE_CAP}+" : count.to_s
  end
end
