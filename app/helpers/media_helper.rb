# Les images que l'application affiche à RÉPÉTITION — vignettes du coffre,
# avatars, icônes de projet — et le seul détail qui décide si elles s'affichent
# ou pas : leur mise en cache.
#
# #873. Le coffre des Griants montrait 77 carrés vides. Ni les octets ni les
# types MIME n'étaient en cause (sonde de production du 2026-08-27 : les 96
# fichiers présents, 77 représentables). Ce qui était en cause, c'est la ROUTE.
#
# `rails_representation_path` produit l'URL de la route *redirect* : un 302 vers
# `/rails/active_storage/disk/…`, puis le fichier — DEUX allers-retours par
# image. Et la réponse finale sort avec les en-têtes par défaut de Rails :
#
#     cache-control: max-age=0, private, must-revalidate
#     cf-cache-status: BYPASS
#
# Donc rien n'est gardé : ni par le navigateur, ni par Cloudflare. Une liste de
# 77 vignettes redemande 154 requêtes À CHAQUE VISITE, sur les six connexions
# simultanées qu'un navigateur accorde par origine. Le serveur, lui, va bien —
# chaque représentation répond en 170 à 360 ms, variante chaude ou froide. Mais
# en file d'attente les dernières arrivent à quatre secondes, et la liste met
# des dizaines de secondes à se remplir. On ouvre le coffre, on voit des carrés
# vides, et on conclut qu'il n'y a pas de vignettes.
#
# La route *proxy* règle les deux d'un coup — c'est d'ailleurs sa raison d'être,
# écrite dans le commentaire de Rails lui-même sur `Representations::ProxyController`
# (« This avoids having a redirect and makes files easier to cache ») : un seul
# aller-retour, et `http_cache_forever public: true`, soit
# `public, max-age=3155695200, immutable`. La deuxième visite ne redemande rien.
#
# À SAVOIR, et c'est le prix à peser : `public` autorise Cloudflare à garder une
# copie de l'image. Ce n'est pas une exposition nouvelle — les deux routes sont
# publiquement accessibles par construction (l'avertissement de Rails vaut pour
# l'une comme pour l'autre) et l'URL est signée, permanente et non devinable.
# Ce qui change, c'est qu'un intermédiaire en détient désormais une copie. Pour
# les vignettes de 176 px d'une app interne, c'est l'arbitrage que Rails propose
# par défaut ; si un jour un coffre doit être hors de portée d'un cache, ce sera
# un contrôleur authentifié, pas un retour au redirect non caché.
module MediaHelper
  # Le chemin d'une variante/représentation, servi par le proxy — donc gardé par
  # le navigateur et par l'edge. À préférer partout où une image est rendue en
  # NOMBRE ou sur CHAQUE page.
  #
  # Réservé aux images affichées. Un TÉLÉCHARGEMENT garde `rails_blob_path(…,
  # disposition: "attachment")` : on ne veut pas qu'un fichier destiné au disque
  # de quelqu'un soit gardé un siècle par un intermédiaire.
  #
  # `rails_storage_proxy_path` est un helper `direct` : il vit sur les url_helpers
  # de l'application, PAS sur le proxy de routes qu'ActionView expose aux vues
  # (contrairement à `rails_representation_path`, qu'on remplace ici). On passe
  # donc par les url_helpers explicitement — c'est le seul chemin qui marche
  # aussi bien dans une vue que dans un test de helper.
  def cached_representation_path(representation)
    Rails.application.routes.url_helpers.rails_storage_proxy_path(representation, only_path: true)
  end

  # Vitesse (2026-10-19) — L'AVATAR SANS REQUÊTE PAR VISAGE. `shared/_avatar`
  # lisait `user.avatar.attached?` : une requête d'attachement par personne
  # affichée, et chaque instance de User la refaisait (la même personne vue
  # dans la My Bar, sur une carte et dans une ligne coûtait trois requêtes).
  # Mesuré sur l'accueil d'un hub chargé : 17 requêtes sur 71. Les avatars de
  # TOUTES les personnes tiennent en une requête (deux avec les blobs) ; on la
  # fait au premier visage de la page, puis chaque User reçoit le sien déjà
  # chargé. Un User dont l'association est déjà chargée (préchargement explicite
  # d'un appelant) n'est jamais touché.
  def precharger_avatar(user)
    return unless user.is_a?(User) && user.persisted?
    association = user.association(:avatar_attachment)
    return if association.loaded?

    @avatars_par_utilisateur ||= ActiveStorage::Attachment
      .where(record_type: "User", name: "avatar").includes(:blob).index_by(&:record_id)
    association.target = @avatars_par_utilisateur[user.id]
    association.loaded!
  end
end
