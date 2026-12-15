require "digest"

class ApiToken < ApplicationRecord
  belongs_to :user
  belongs_to :hub, optional: true
  scope_regime :hub, optional: true # ISC-204/225 — hub_id nullable (token Planto sans hub)

  # ISC-225 — un token porte un ou plusieurs scopes d'interface. `projecto` = accès
  # à l'API hub-scopée historique ; les autres suivent l'enum InterfaceGrant ;
  # `network` (ISC-237/238) = API réseau superadmin, cross-hub (hub_id nul).
  #
  # 2026-10-18 — `asbl:standing` : un scope ÉTROIT, pas une interface. Il n'ouvre
  # qu'une seule question, « cette adresse est-elle en ordre de cotisation dans ce
  # hub ? » (`POST /api/v1/asbl/standing`), pour le jeton que détient Semisto
  # Terranova (le SaaS public de design) afin d'accorder la remise membre sur le
  # plan Home. Ce jeton ne peut RIEN d'autre : il ne porte que ce scope.
  ASBL_STANDING = "asbl:standing"
  # Les scopes de SERVICE ne s'émettent qu'à la main, un par un : jamais en lot
  # (jeton OAuth du serveur MCP, jeton de Nova).
  SERVICE_SCOPES = [ ASBL_STANDING ].freeze
  SCOPES = (%w[projecto network] + InterfaceGrant::INTERFACES + SERVICE_SCOPES).freeze
  # Lentilles retirées du formulaire de création (et de l'émission OAuth MCP) :
  # les jetons déjà en base qui les portent restent valides (`SCOPES` / `grantable?`).
  OBSOLETE_SCOPES = %w[conceptio in_situ nurserio planto builder].freeze
  # Catalogue proposé à la création d'un jeton personnel : connu, hors `network`
  # (superadmin) et hors lentilles obsolètes.
  ISSUABLE_SCOPES = (SCOPES - %w[network] - OBSOLETE_SCOPES).freeze

  validates :name, presence: true
  validates :scopes, presence: true
  validate :scopes_are_known

  # Défaut applicatif : un token créé sans scope explicite mais rattaché à un hub
  # est un token Projecto (compatibilité avec le code d'émission existant).
  before_validation :default_scopes

  before_create :generate_token

  # Raw token is only available on the instance right after creation.
  attr_reader :raw_token

  scope :active, -> { where(revoked_at: nil).where("expires_at IS NULL OR expires_at > ?", Time.current) }

  def self.authenticate(raw)
    return nil if raw.blank?
    token = active.find_by(token_digest: Digest::SHA256.hexdigest(raw))
    token&.touch(:last_used_at)
    token
  end

  def revoke! = update!(revoked_at: Time.current)

  # ISC-225 — ce token PORTE-t-il `scope` ? Ne dit rien des droits du porteur :
  # ne pas consommer directement pour autoriser une requête (cf. `scope?`).
  def carries?(name) = Array(scopes).include?(name.to_s)

  # ISC-372 — **un jeton ne donne jamais plus que son porteur.** La question
  # d'autorisation n'est pas « ce jeton porte-t-il le scope ? » mais « son porteur
  # a-t-il ce droit, ici, maintenant ? ». Sans cette intersection, un membre sans
  # InterfaceGrant pouvait s'émettre un jeton `administratio` et lire toute la
  # comptabilité du hub — le formulaire d'émission acceptait n'importe quel scope.
  #
  # ISC-373 — la vérification est PAR REQUÊTE, jamais figée à l'émission : retirer
  # un grant ferme le jeton à la requête suivante, sans avoir à le révoquer.
  def scope?(name, hub = Current.hub) = carries?(name) && self.class.grantable?(name, user, hub)

  # Les scopes réellement exerçables ici = portés ∩ droits du porteur. C'est ce que
  # doit rendre `terranova me` : la réponse honnête à « qu'ai-je le droit de faire ».
  def effective_scopes(hub = Current.hub)
    Array(scopes).select { |name| self.class.grantable?(name, user, hub) }
  end

  # Le porteur a-t-il ce droit, indépendamment de tout jeton ? Source unique de la
  # correspondance scope → droit : `projecto` s'atteint par Membership (ISC-203),
  # `network` par superadmin, `asbl:standing` par le rôle admin du hub (la même
  # garde que le reste de l'API ASBL), le reste par InterfaceGrant (`planto` étant
  # global, donc hors hub — `User#granted?` s'en charge).
  # Les scopes qu'on peut encore COCHER à la création d'un jeton personnel, parmi
  # ceux que la personne détient réellement (`grantable?`). `network` et les
  # lentilles obsolètes restent hors formulaire ; un jeton réseau se pose depuis
  # /network, et un jeton historique qui porte une lentille obsolète continue
  # d'autoriser via `scope?` / `effective_scopes`.
  def self.grantable_scopes_for(user, hub)
    ISSUABLE_SCOPES.select { |scope| grantable?(scope, user, hub) }
  end

  def self.grantable?(scope, user, hub = Current.hub)
    return false unless user
    case scope.to_s
    when "projecto" then hub.present? && user.memberships.exists?(hub_id: hub.id)
    when "network"  then user.superadmin?
    when ASBL_STANDING then hub.present? && user.memberships.exists?(hub_id: hub.id, role: "admin")
    else user.granted?(scope, hub: hub)
    end
  end

  private

  def default_scopes
    self.scopes = [ "projecto" ] if Array(scopes).empty? && hub_id.present?
  end

  def scopes_are_known
    unknown = Array(scopes).map(&:to_s) - SCOPES
    errors.add(:scopes, :inclusion) if unknown.any?
  end

  def generate_token
    @raw_token = SecureRandom.urlsafe_base64(32)
    self.token_digest = Digest::SHA256.hexdigest(@raw_token)
  end
end
