# ISC-202 — accès explicite aux interfaces de la constellation. Projecto n'est
# PAS ici : il s'atteint par simple Membership (ISC-203). Chaque interface
# hub-scopée exige un hub ; Planto est globale (hub_id doit être null).
#
# Décisions actées (ISA 2026-07-02 c) : grants explicites pour tous, admins
# compris (un admin s'auto-attribue un grant, visible/auditable) ; grant Planto
# attribué par un admin de hub et tracé (granted_by + source_hub).
class InterfaceGrant < ApplicationRecord
  HUB_INTERFACES = %w[financio administratio contacto conceptio academio in_situ nurserio].freeze
  # ISC-1134 (#1181) — `builder` rejoint `planto` : le Terranova Builder gouverne
  # un produit UNIQUE, qu'aucun hub ne possède. Un grant par hub y ferait de la
  # même personne une bâtisseuse en Wallonie et une visiteuse en Catalogne, sur
  # la même demande. La contrainte DB `interface_grants_hub_presence` dit la même
  # chose (migration `AllowGlobalBuilderGrants`), et `ApiToken::SCOPES` en dérive
  # par construction.
  GLOBAL_INTERFACES = %w[planto builder].freeze
  INTERFACES = (HUB_INTERFACES + GLOBAL_INTERFACES).freeze

  # Hub requis par-interface (ci-dessous), null pour planto — d'où optional.
  scope_regime :hub, optional: true # ISC-204/202

  belongs_to :user
  belongs_to :hub, optional: true
  belongs_to :granted_by, class_name: "User", optional: true
  belongs_to :source_hub, class_name: "Hub", optional: true

  validates :interface, inclusion: { in: INTERFACES }
  validates :user_id, uniqueness: { scope: %i[interface hub_id] }
  validate :hub_matches_interface_regime

  scope :for_interface, ->(name) { where(interface: name.to_s) }

  # ISC-205 / décision 2026-07-02 c : les lentilles qu'un admin attribue depuis
  # « Personnes et rôles ». Projecto n'y est pas (simple Membership, ISC-203).
  # 2026-10-27 : In Situ, Nurserio, Planto et le Builder ne s'attribuent plus
  # d'ici ; leurs grants existants restent en base.
  GERABLES_DEPUIS_LE_HUB = %w[financio administratio contacto conceptio academio].freeze

  # Le geste d'ATTRIBUTION depuis un hub, partagé par l'écran v1
  # (`HubSettings::PeopleController#grant`), l'écran v2 (`MyHubReglagesController`)
  # et `/api/v1/interface_grants` : un grant tracé (`granted_by`, hub d'origine)
  # et un `Event` auditable. Rend le grant, enregistré ou porteur de ses erreurs
  # (déjà accordé, régime de hub) ; l'appelant choisit comment le dire.
  #
  # Seules les lentilles GÉRABLES d'ici s'attribuent : Planto, le Builder, In
  # Situ et Nurserio sont gelés (2026-10-27), et un admin de hub ne se fait pas
  # bâtisseur du réseau par l'API. Lève `LentilleInconnue` pour tout le reste.
  class LentilleInconnue < StandardError; end

  def self.accorder_depuis_hub(hub:, user:, interface:, par:)
    raise LentilleInconnue, interface.to_s unless GERABLES_DEPUIS_LE_HUB.include?(interface.to_s)

    grant = new(user: user, interface: interface.to_s, granted_by: par)
    if GLOBAL_INTERFACES.include?(grant.interface)
      grant.source_hub = hub # tracé réseau, hub null (contrainte DB)
    else
      grant.hub = hub
    end
    transaction do
      grant.journaliser!("interface_grant_granted", par) if grant.save
    end
    grant
  end

  # Le grant que CE hub gouverne pour une personne et une lentille gérable :
  # hub-scopé, borné au hub ; global, révocable seulement par le hub qui l'a
  # attribué (source_hub). nil sinon.
  def self.gouverne_par(hub, user, interface)
    interface = interface.to_s
    return nil unless GERABLES_DEPUIS_LE_HUB.include?(interface)

    scope = user.interface_grants.for_interface(interface)
    if GLOBAL_INTERFACES.include?(interface)
      scope.where(hub_id: nil, source_hub_id: hub.id).first
    else
      scope.where(hub_id: hub.id).first
    end
  end

  # Le geste de RETRAIT, journalisé avant la suppression (l'Event garde la cible).
  def retirer_depuis_hub!(par:)
    transaction do
      journaliser!("interface_grant_revoked", par)
      destroy!
    end
  end

  def journaliser!(action, par)
    Event.create!(action: action, actor: par, target: self,
                  details: { interface: interface, user_id: user_id, hub_id: hub_id, source_hub_id: source_hub_id })
  end

  private

  # Miroir applicatif de la contrainte DB (interface_grants_hub_presence) : une
  # interface globale (planto) interdit le hub ; une interface hub-scopée l'exige.
  def hub_matches_interface_regime
    if GLOBAL_INTERFACES.include?(interface)
      errors.add(:hub_id, :must_be_blank) if hub_id.present?
    elsif HUB_INTERFACES.include?(interface)
      errors.add(:hub_id, :blank) if hub_id.blank?
    end
  end
end
