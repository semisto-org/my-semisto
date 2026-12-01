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
