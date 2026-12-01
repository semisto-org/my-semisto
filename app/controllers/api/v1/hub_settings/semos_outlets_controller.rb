module Api
  module V1
    module HubSettings
      # Les DÉBOUCHÉS SEMOS des pôles et leurs BONS (epic #826 phase 7, ISC-1607),
      # par l'API — le miroir de `::HubSettings::SemosOutletsController`. Mêmes
      # méthodes de modèle (`SemosOutlet.seed_ratified!`, `Semos::Purchase`),
      # même garde (admins du hub).
      #
      # L'ACHAT n'est pas ici : il se fait dans My Semisto, avec la session du
      # membre et sa confirmation explicite (P33) ; un jeton est celui d'un
      # compte, jamais le portefeuille d'un membre (P50).
      class SemosOutletsController < BaseController
        FIELDS = %i[pole_id title description price_cents member_yearly_cap pole_wide_cap stock
                    available_from available_until active position training_type_id promo_amount_cents].freeze

        def index
          outlets = current_hub.semos_outlets.includes(:pole).ordered
          render json: { semos_outlets: outlets.map { self.class.outlet_json(_1) } }
        end

        def create
          fields = attrs(:semos_outlet, *FIELDS)
          outlet = current_hub.semos_outlets.new(fields.except(:pole_id).merge(created_by: Current.user))
          outlet.pole = current_hub.poles.find(fields[:pole_id])
          save_and_render(outlet, :created)
        end

        def update
          outlet = current_hub.semos_outlets.find(params[:id])
          outlet.assign_attributes(attrs(:semos_outlet, *(FIELDS - [ :pole_id ])))
          save_and_render(outlet, :ok)
        end

        def seed_ratified
          created = SemosOutlet.seed_ratified!(current_hub, actor: Current.user)
          render json: { semos_outlets: created.map { self.class.outlet_json(_1) } }, status: :created
        end

        def self.outlet_json(outlet)
          { id: outlet.id, pole_id: outlet.pole_id, pole: outlet.pole.label, title: outlet.title,
            description: outlet.description, price_cents: outlet.price_cents,
            member_yearly_cap: outlet.member_yearly_cap, pole_wide_cap: outlet.pole_wide_cap,
            stock: outlet.stock, available_from: outlet.available_from, available_until: outlet.available_until,
            active: outlet.active, on_sale: outlet.on_sale?, position: outlet.position,
            training_type_id: outlet.training_type_id, promo_amount_cents: outlet.promo_amount_cents }
        end

        private

        def save_and_render(outlet, status)
          if outlet.save
            render json: { semos_outlet: self.class.outlet_json(outlet) }, status: status
          else
            render_error("invalid", :unprocessable_content, messages: outlet.errors.full_messages)
          end
        end
      end
    end
  end
end
