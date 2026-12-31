module Api
  module V1
    # v2 (A17) : ce que lisent les écrans React des gestes de masse des Membres,
    # à côté de la liste (`/app/administration/members`) :
    #
    # - `contacts` : les contacts du hub à promouvoir en membres adhérents (v1
    #   `from_contacts`). Leurs adresses ne se lisent que pour qui peut les
    #   promouvoir : un admin du hub. Pour un autre porteur de la lentille, la
    #   coquille seule et `contacts: null` (l'écran le dit), jamais la liste.
    # - `fee_scale` : le barème des cotisations (v1 `membership_fee_rates#index`),
    #   lisible par la lentille comme en v1 ; ajouter ou retirer une période
    #   reste un geste d'admin (`admin`).
    #
    # Les gestes eux-mêmes passent par l'API existante (`/administratio/members/
    # promote_contacts`, `/administratio/membership_fee_rates`), qui appelle les
    # mêmes méthodes de modèle que la v1, gardée de même.
    class MyAdministrationMembersBulkController < Administratio::BaseController
      include ::Administratio::ScreenV2

      def contacts
        admin = hub_admin?
        list = if admin
          Contact.promotable_to_membership(current_hub).order(:organisation_name, :last_name, :first_name)
                 .map { |c| { id: c.id, name: c.display_name, email: c.email } }
        end
        render json: { administration_promotion: framed(nil, requested_fiscal_year).merge(admin: admin, contacts: list,
                                                                                     offered_until: Contact.offered_membership_end.iso8601) }
      end

      def fee_scale
        admin = hub_admin?
        structures = current_hub.structures.ordered.to_a
        default = Structure.default_for(current_hub)
        rows = current_hub.membership_fee_rates.includes(:structure).order(valid_from: :desc, membership_type: :asc).map do |r|
          {
            id: r.id,
            type: { key: r.membership_type, label: ::Administratio::MembersView.type_label(r.membership_type) },
            structure: r.structure&.name,
            amount_cents: r.amount_cents,
            from: r.valid_from.iso8601,
            until: r.valid_until&.iso8601,
            started: r.started?
          }
        end
        render json: { administration_rate_scale: framed(nil, requested_fiscal_year).merge(
          admin: admin,
          rows: rows,
          options: {
            types: ::Administratio::MembersView.options[:types],
            structures: structures.map { |s| { key: s.id.to_s, label: s.name } },
            default_structure: default&.id&.to_s
          },
          # La v1 propose une période qui commence au 1er janvier prochain.
          news_item: { type: "adherent", from: Date.current.beginning_of_year.next_year.iso8601 }
        ) }
      end

      private

      def hub_admin? = Current.user.memberships.find_by(hub_id: current_hub.id)&.admin? || false
    end
  end
end
