# ISC-1385 (#1326) — LA CARTE PUBLIQUE D'UN PLAN.
#
# « Pour chaque version enregistrée du plan, on doit pouvoir publier une version
# publique » (Michael, 2026-09-19). La publication est un recordable, enfant
# spine de la scène : elle hérite de l'activité, de la corbeille, de la
# recherche et de l'API sans qu'on écrive une ligne pour ça.
#
# ── UNE PUBLICATION PAR DESIGN, UNE URL STABLE ─────────────────────────────
#
# Décision de Michael (2026-09-19, confirmée en commentaire d'issue) : le slug
# vit sur la PUBLICATION, pas sur la version. Republier une autre version plus
# tard change `design_version_id` et rien d'autre — c'est ce qui permet de
# communiquer sur l'adresse, de l'imprimer sur un flyer, de la mettre dans une
# newsletter. L'historique des versions publiées est dans les événements de la
# spine ; il n'a pas à peupler l'espace des URLs.
#
# ── CE QUI SORT DE L'AUTHENTIFICATION ──────────────────────────────────────
#
# La page publique lit `publication → design_version.snapshot`, la scène pour
# le fond, et le catalogue botanique. RIEN d'autre : pas les enfants vivants de
# la scène, pas les membres, pas les prix, pas les commentaires. Le plan publié
# est FIGÉ — modifier le plan après coup ne change pas ce que le public voit,
# et c'est exactement ce qu'on attend d'une carte dont on a donné l'adresse.
class PlanPublication < ApplicationRecord
  include Recordable

  # Le slug d'une carte publique. Minuscules, chiffres et tirets, jamais deux
  # tirets de suite ni de tiret aux bords : une adresse qu'on dicte au
  # téléphone.
  SLUG_FORMAT = /\A[a-z0-9]+(?:-[a-z0-9]+)*\z/
  SLUG_RANGE = (3..60).freeze

  # Ce que le slug ne peut pas être : tout ce qui vit déjà à la racine de
  # l'hôte, plus les mots que l'app se réserve. Le premier segment de
  # `design.semisto.org/:slug` est une racine partagée — sans cette liste, un
  # plan nommé « API » masquerait l'API.
  RESERVED_SLUGS = %w[
    api up assets plans p robots sitemap cable rails admin
    session sessions login logout users user my public design
    inscription payer stripe favicon manifest service-worker
  ].freeze

  # Combien de temps une adresse abandonnée continue de mener au plan. Un mois :
  # le temps qu'un flyer imprimé finisse sa vie utile.
  SLUG_GRACE = 30.days

  belongs_to :design_version, class_name: "DesignVersion"
  belongs_to :design_project, class_name: "Project"

  validates :slug, presence: true, length: { in: SLUG_RANGE },
                   format: { with: SLUG_FORMAT },
                   uniqueness: { case_sensitive: false }
  validate :slug_is_not_reserved
  validate :version_is_named
  validate :version_belongs_to_the_design
  validate :at_most_one_active_per_design

  before_validation :normalize_slug

  scope :active, -> { where(unpublished_at: nil) }

  # ── Résolution d'une adresse publique ────────────────────────────────────
  #
  # Trois réponses, et trois seulement :
  #   [publication, :ok]    — l'adresse courante d'une publication active
  #   [publication, :moved] — une adresse abandonnée, encore dans sa fenêtre
  #   [publication, :gone]  — une publication retirée (410, pas 404 : un 404
  #                           laisserait croire à une faute de frappe)
  #   [nil, :missing]       — rien de connu sous ce nom
  def self.resolve(slug)
    slug = slug.to_s.downcase
    if (found = find_by(slug: slug))
      return [ found, found.servable? ? :ok : :gone ]
    end
    if (moved = with_previous_slug(slug))
      return [ moved, moved.servable? ? :moved : :gone ]
    end

    [ nil, :missing ]
  end

  # Les anciens slugs vivent dans un tableau jsonb `[{slug:, retired_at:}]`.
  # Containment (`@>`) plutôt qu'un LIKE : l'index GIN le sert.
  def self.with_previous_slug(slug)
    candidate = where("previous_slugs @> ?", [ { slug: slug } ].to_json).order(updated_at: :desc).first
    return nil unless candidate

    entry = candidate.previous_slugs.find { |e| e["slug"] == slug }
    retired = parse_time(entry && entry["retired_at"])
    return nil if retired.nil? || retired < SLUG_GRACE.ago

    candidate
  end

  # Un horodatage relu d'un jsonb peut être n'importe quoi (import, écriture par
  # l'API) : on ne fait jamais échouer une résolution d'URL là-dessus.
  def self.parse_time(value)
    Time.zone.parse(value.to_s)
  rescue ArgumentError, TypeError
    nil
  end

  # Le slug proposé pour un design : le nom du projet translittéré, suffixé
  # tant qu'il est pris. `parameterize` fait la translittération FR (« forêt »
  # → « foret »), et on borne la longueur AVANT de suffixer pour qu'un nom de
  # 80 caractères ne produise pas un slug invalide.
  def self.slug_for(project_name)
    base = project_name.to_s.parameterize.first(SLUG_RANGE.max - 4).sub(/-+\z/, "")
    base = "plan" if base.length < SLUG_RANGE.min
    return base if available?(base)

    (2..).each do |n|
      candidate = "#{base}-#{n}"
      return candidate if available?(candidate)
    end
  end

  def self.available?(slug) = !RESERVED_SLUGS.include?(slug) && !exists?(slug: slug)

  # ── État ─────────────────────────────────────────────────────────────────

  # « Active » au sens de l'INVARIANT : c'est ce que garde l'index partiel, et
  # ce que lit la validation « une seule par design ». Volontairement aveugle à
  # la spine — la validation court pendant `Recording.compose!`, AVANT que le
  # recording n'existe ; la faire dépendre de lui la désarmerait à la création.
  def active? = unpublished_at.nil?

  # « Servable » au sens du MONDE : active, et pas à la corbeille. Mettre la
  # publication à la corbeille doit éteindre l'adresse — sans cette ligne, un
  # geste de corbeille (écran ou API) laissait la carte en ligne, ce qui est la
  # forme la plus discrète de fuite qu'on puisse imaginer ici.
  def servable? = active? && recording&.status == "active"

  def public_url(host: nil) = "https://#{public_address(host: host)}"

  # L'adresse SANS le schéma : c'est ce qu'on lit sur un badge et ce qu'on dicte
  # au téléphone — « design.semisto.org/jardin-foret-de-beauvechain ».
  def public_address(host: nil) = "#{host || PlanPublication.public_host}/#{slug}"

  # L'hôte de la vitrine. Réglable par l'environnement : le DNS et le domaine
  # Coolify sont le geste de Michael (décision 2026-09-19), le code n'en dépend
  # que pour AFFICHER l'adresse — la carte se sert aussi sur l'app.
  def self.public_host = ENV["DESIGN_HOST"].presence || "design.semisto.org"

  # Publier (ou republier) : la version pointée change, le slug non.
  def publish!(version_recording)
    update!(design_version: version_recording.recordable, published_at: Time.current, unpublished_at: nil)
  end

  def unpublish! = update!(unpublished_at: Time.current)

  # Renommer l'adresse : l'ancienne rejoint l'historique, horodatée. On ne
  # garde pas deux fois le même, et on oublie ce qui a dépassé la fenêtre.
  # EN MÉMOIRE — c'est l'appelant qui sauve, pour qu'un slug refusé revienne en
  # 422 dans le panneau plutôt qu'en 500.
  def rename_slug(new_slug)
    old = slug
    self.slug = new_slug.to_s.strip.downcase.presence
    return if slug == old || old.blank?

    self.previous_slugs = previous_slugs.reject { |e| [ slug, old ].include?(e["slug"]) }
                                        .select { |e| (t = self.class.parse_time(e["retired_at"])) && t >= SLUG_GRACE.ago }
    previous_slugs << { "slug" => old, "retired_at" => Time.current.iso8601 }
  end

  def rename_slug!(new_slug)
    rename_slug(new_slug)
    save!
  end

  # ── Réglages de la carte ─────────────────────────────────────────────────

  # Le titre de la carte. `design_project` et non `recording.bucket` en premier :
  # à la composition, le recording n'existe pas encore — et c'est exactement le
  # moment où l'on a besoin d'un titre.
  def display_title = settings["title"].presence || design_project&.name.presence || recording&.bucket&.name.to_s
  def intro = settings["intro"].to_s
  def show_patches? = settings.fetch("show_patches", true) != false
  def show_background? = settings.fetch("show_background", true) != false

  # La caméra, dans la CONVENTION DU CANVAS : `translate(x y) scale(s)` sur le
  # monde 1600×900. La même que celle que l'éditeur écrit sur son groupe
  # `world` — c'est ce qui permet au bouton « Utiliser la vue actuelle » de la
  # recopier telle quelle, sans conversion et sans embarquer l'éditeur.
  def camera
    cam = settings["camera"] || {}
    { "x" => cam["x"].to_f, "y" => cam["y"].to_f, "s" => (cam["s"].presence || 1).to_f.clamp(0.2, 12.0) }
  end

  private

  def normalize_slug
    self.slug = slug.to_s.strip.downcase.presence
  end

  def slug_is_not_reserved
    return if slug.blank?

    errors.add(:slug, :reserved) if RESERVED_SLUGS.include?(slug)
  end

  # Jamais une version `auto` : les enregistrements automatiques sont des
  # filets, pas des états qu'on assume publiquement. Michael l'a dit en
  # premier — « pour chaque version enregistrée du plan (PAS les
  # enregistrements automatiques) ».
  def version_is_named
    return if design_version.nil?

    errors.add(:design_version, :not_named) unless design_version.named?
  end

  def version_belongs_to_the_design
    return if design_version.nil? || design_project_id.nil?

    bucket_id = design_version.recording&.bucket_id
    return if bucket_id.nil? || bucket_id == design_project_id

    errors.add(:design_version, :foreign_design)
  end

  # L'invariant vit AU MODÈLE (et en index partiel) : l'API polymorphe
  # contourne les gardes de contrôleur.
  def at_most_one_active_per_design
    return unless active? && design_project_id

    rivals = self.class.active.where(design_project_id: design_project_id)
    rivals = rivals.where.not(id: id) if persisted?
    errors.add(:base, :already_published) if rivals.exists?
  end
end
