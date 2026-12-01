# ISC-1160 (#1184) — LES NOUVEAUTÉS.
#
# Le pendant du dépôt : on a demandé, on lit que c'est arrivé. L'écran POSE
# `builder_news_seen_at` en le rendant — visiter, c'est avoir lu, et demander un
# geste de plus (« marquer comme lu ») serait demander à quelqu'un de confirmer
# ce qu'il vient de faire.
#
# La date se pose APRÈS avoir calculé ce qui est neuf : sinon la visite ferait
# disparaître le repère avant même qu'on ait pu le montrer.
class Builder::NewsController < Builder::BaseController
  def index
    @nouveautes = BuilderNews.by_day(BuilderNews.delivered(scope: demandes).limit(PLAFOND).to_a)
    @depuis = Current.user&.builder_news_seen_at
    marquer_comme_lu
  end

  private

  # Deux cents entrées : au-delà, personne ne fait défiler, et `?since=` sur
  # l'API sert exactement à reprendre un flux plus long.
  PLAFOND = 200

  def demandes
    visible_recordings.where(bucket_id: builder_project.id)
  end

  # `update_column` et non `update!` : poser une date de lecture ne doit ni
  # valider l'utilisateur entier, ni toucher `updated_at`, ni déclencher les
  # callbacks du profil. C'est un marque-page, pas une modification de compte.
  def marquer_comme_lu
    return if Current.user.nil?

    Current.user.update_column(:builder_news_seen_at, Time.current)
  end
end
