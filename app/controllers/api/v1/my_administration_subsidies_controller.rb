module Api
  module V1
    # v2 : les Subsides d'Administratif (A23), pour l'écran React
    # `/app/administration/subsidies`, jumeau de `Administratio::SubsidiesController`.
    #
    #   GET    /my/administration/subsidies?structure_id=          les subsides d'une structure
    #   GET    /my/administration/subsidies/:id                    la fiche du tiroir
    #   POST   /my/administration/subsidies                        un subside neuf
    #   PATCH  /my/administration/subsidies/:id                    le modifier (formulaire du tiroir)
    #   DELETE /my/administration/subsidies/:id                    le supprimer (ses pièces restent, sans subside)
    #   PATCH  /my/administration/subsidies/:id/field              une cellule du tableau
    #   POST   /my/administration/subsidies/:id/records             relier des tranches ou des dépenses
    #   DELETE /my/administration/subsidies/:id/records/:sorte/:record_id   en détacher une
    #
    # LA GARDE EST CELLE DE LA v1 : le scope `administratio` croisé avec le
    # grant du hub (pas de réserve aux admins, comme l'écran v1). Tout se
    # cherche dans le hub courant : un subside, une structure, un bailleur, un
    # projet, un pôle ou une pièce d'un autre hub est un 404.
    class MyAdministrationSubsidiesController < Administratio::BaseController
      include ::Administratio::ScreenV2

      # La liste blanche de la v1 (`INLINE_FIELDS`).
      FIELDS = %w[title reference status granted decided_on report_due_on].freeze
      DATES = %w[decided_on report_due_on].freeze
      SORT_KINDS = { "installments" => :revenues, "expenses" => :expenses }.freeze

      before_action :find, only: %i[show update destroy field link detach]

      # Le subside regarde toujours UNE structure (v1 `set_structure_filter(required: true)`) :
      # celle choisie, sinon la structure par défaut du hub.
      def index
        structure = requested_structure || Structure.default_for(current_hub)
        view = ::Administratio::SubsidiesView.new(hub: current_hub, user: Current.user, structure: structure)
        render json: { administration_subsidies: framed(structure, requested_fiscal_year).merge(view.as_json) }
      end

      def show
        render json: { subsidy: record_sheet }
      end

      def create
        @subsidy = current_hub.subsidies.new(subsidy_params)
        @subsidy.structure ||= Structure.default_for(current_hub)
        return refusal(@subsidy) unless @subsidy.save
        render json: { subsidy: record_sheet, message: I18n.t("administratio.subsidies.created") }, status: :created
      end

      def update
        return refusal(@subsidy) unless @subsidy.update(subsidy_params)
        render json: { subsidy: record_sheet, message: I18n.t("administratio.subsidies.saved") }
      end

      # Comme la v1 : ses tranches et ses dépenses restent en compta, sans subside.
      def destroy
        @subsidy.destroy!
        render json: { message: I18n.t("administratio.subsidies.deleted") }
      end

      # UNE cellule, avec les validations du formulaire. Le montant se lit
      # strictement (`granted_euros`), une date doit être une date.
      def field
        field = params[:field].to_s
        return render_error("invalid", :unprocessable_content, field: field, messages: [ "Champ non modifiable" ]) unless FIELDS.include?(field)
        raw = params[:value].to_s.strip
        if DATES.include?(field)
          date = raw.presence && (Date.iso8601(raw) rescue :invalide)
          if date == :invalide
            @subsidy.errors.add(field, :invalid)
            return refusal(@subsidy, field: field)
          end
          @subsidy.assign_attributes(field => date)
        else
          @subsidy.assign_attributes((field == "granted" ? "granted_euros" : field) => raw)
        end
        return refusal(@subsidy, field: field) unless @subsidy.save
        render json: { row: ::Administratio::SubsidiesView.row(@subsidy.reload) }
      end

      # Relier des tranches (recettes) ou des dépenses : celles de la
      # structure du subside, sans subside encore. Le lien est analytique : il
      # reste libre dans un exercice clôturé (`FISCAL_FREE_ATTRIBUTES`), comme
      # en v1. Une pièce qui refuse quand même est dite, les autres sont reliées.
      def link
        scope = records(params[:kind]) or return render_error("invalid", :unprocessable_content, messages: [ "Sorte de pièce inconnue" ])
        refused = []
        linked = scope.where(id: Array(params[:ids]), subsidy_id: nil, structure_id: @subsidy.structure_id).to_a.count do |record|
          record.update(subsidy: @subsidy).tap { |ok| refused << { name: record.name.presence || record.piece_reference, messages: record.errors.full_messages } unless ok }
        end
        render json: { subsidy: record_sheet, message: I18n.t("administratio.subsidies.linked", count: linked), refusal: refused }
      end

      def detach
        scope = records(params[:kind]) or return render_error("invalid", :unprocessable_content, messages: [ "Sorte de pièce inconnue" ])
        record = scope.where(subsidy_id: @subsidy.id).find(params[:record_id])
        return record_refusal(record) unless record.update(subsidy: nil)
        render json: { subsidy: record_sheet, message: I18n.t("administratio.subsidies.unlinked") }
      end

      private

      def find = @subsidy = current_hub.subsidies.find(params[:id])

      def record_sheet = ::Administratio::SubsidiesView.record_sheet(@subsidy.reload)

      def records(kind)
        association = SORT_KINDS[kind.to_s] or return nil
        current_hub.public_send(association)
      end

      def refusal(subsidy, field: nil)
        render_error("invalid", :unprocessable_content, messages: subsidy.errors.full_messages, field: field,
                                                        fields: subsidy.errors.to_hash(true).transform_keys(&:to_s))
      end

      # Les champs du formulaire v1 (`subsidy_params`), le montant en euros lu
      # strictement. Une structure, un bailleur, un projet ou un pôle d'un
      # autre hub ne s'accroche à rien : 404.
      def subsidy_params
        attrs = params.permit(:structure_id, :funder_id, :funder_name, :title, :reference, :project_id, :pole_id, :status, :granted_euros,
                              :decided_on, :period_starts_on, :period_ends_on, :report_due_on, :reported_on, :notes).to_h
        { "structure_id" => current_hub.structures, "funder_id" => current_hub.contacts,
          "project_id" => current_hub.projects, "pole_id" => current_hub.poles }.each do |key, reach|
          next unless attrs.key?(key)
          attrs[key] = attrs[key].present? ? reach.find(attrs[key]).id : nil
        end
        attrs.delete("structure_id") if attrs["structure_id"].nil? && attrs.key?("structure_id")
        %w[title reference funder_name notes].each { |k| attrs[k] = attrs[k].to_s.strip if attrs.key?(k) }
        attrs
      end
    end
  end
end
