module Api
  module V1
    module Plant
      # Annexes d'une fiche botanique — noms communs, photos, liens/sources, notes
      # de terrain. Un seul contrôleur pour les quatre : elles partagent la même
      # mécanique polymorphe (`target`), donc écrire quatre contrôleurs jumeaux
      # serait quatre fois la même correction à faire le jour d'un défaut.
      #
      # Ce sont ces annexes qui rendent le catalogue GÉRABLE à distance : ajouter
      # une photo, brancher un lien PFAF ou verser un nom vernaculaire est le
      # travail quotidien d'entretien d'une base botanique, et il se faisait
      # jusqu'ici uniquement à la main dans l'interface.
      class AnnexesController < BaseController
        KINDS = {
          "common_names" => ::Plant::CommonName,
          "photos"       => ::Plant::Photo,
          "references"   => ::Plant::Reference,
          "notes"        => ::Plant::Note
        }.freeze

        TARGETS = {
          "genera"    => ::Plant::Genus,
          "species"   => ::Plant::Species,
          "varieties" => ::Plant::Variety
        }.freeze

        before_action :set_kind
        before_action -> { require_scope!(:planto) }, only: %i[create update destroy]

        def index
          target = find_target!
          render json: { @kind_key => serialize(@model.where(target: target)) }
        end

        def create
          target = find_target!
          record = @model.new(annex_params.merge(target: target))
          attach_image(record)
          record.save!
          render json: serialize(record), status: :created
        end

        def update
          record = @model.find(params[:id])
          record.update!(annex_params)
          attach_image(record)
          render json: serialize(record)
        end

        def destroy
          @model.find(params[:id]).destroy!
          head :no_content
        end

        private

        def set_kind
          @kind_key = params[:kind].to_s
          @model = KINDS[@kind_key]
          render_error("unknown_annex_kind", :not_found) if @model.nil?
        end

        # La cible est résolue depuis une liste close : un paramètre d'URL ne choisit
        # jamais quelle classe Ruby on constantise.
        def find_target!
          klass = TARGETS.fetch(params[:target_kind].to_s) { raise ActiveRecord::RecordNotFound }
          klass.find(params[:target_id])
        end

        # Une photo peut arriver en multipart (fichier) ou par URL externe — les deux
        # cohabitent déjà dans la base (l'import legacy a versé des URLs Wikimedia).
        def attach_image(record)
          return unless record.respond_to?(:image) && params[:image].present?

          record.image.attach(params[:image])
        end

        def annex_params
          columns = @model.columns_hash.except("id", "created_at", "updated_at", "target_id", "target_type")
          params.permit(*columns.keys)
        end

        def serialize(records)
          if records.respond_to?(:map)
            records.map { |record| annex_json(record) }
          else
            annex_json(records)
          end
        end

        def annex_json(record)
          json = record.attributes.except("target_id", "target_type")
          json["display_url"] = record.display_url if record.respond_to?(:display_url)
          json
        end
      end
    end
  end
end
