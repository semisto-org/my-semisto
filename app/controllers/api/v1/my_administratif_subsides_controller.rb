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
    #   DELETE /my/administration/subsidies/:id/records/:sorte/:piece_id   en détacher une
    #
    # LA GARDE EST CELLE DE LA v1 : le scope `administratio` croisé avec le
    # grant du hub (pas de réserve aux admins, comme l'écran v1). Tout se
    # cherche dans le hub courant : un subside, une structure, un bailleur, un
    # projet, un pôle ou une pièce d'un autre hub est un 404.
    class MyAdministratifSubsidesController < Administratio::BaseController
      include ::Administratio::EcranV2

      # La liste blanche de la v1 (`CHAMPS_EN_LIGNE`).
      CHAMPS = %w[title reference status granted decided_on report_due_on].freeze
      DATES = %w[decided_on report_due_on].freeze
      SORTES = { "installments" => :revenues, "expenses" => :expenses }.freeze

      before_action :trouver, only: %i[show update destroy champ relier detacher]

      # Le subside regarde toujours UNE structure (v1 `set_structure_filter(required: true)`) :
      # celle choisie, sinon la structure par défaut du hub.
      def index
        structure = structure_demandee || Structure.default_for(current_hub)
        vue = ::Administratio::SubsidesVue.new(hub: current_hub, user: Current.user, structure: structure)
        render json: { administratif_subsides: cadre(structure, exercice_demande).merge(vue.as_json) }
      end

      def show
        render json: { subside: fiche }
      end

      def create
        @subside = current_hub.subsidies.new(subside_params)
        @subside.structure ||= Structure.default_for(current_hub)
        return refus(@subside) unless @subside.save
        render json: { subside: fiche, message: I18n.t("administratio.subsidies.created") }, status: :created
      end

      def update
        return refus(@subside) unless @subside.update(subside_params)
        render json: { subside: fiche, message: I18n.t("administratio.subsidies.saved") }
      end

      # Comme la v1 : ses tranches et ses dépenses restent en compta, sans subside.
      def destroy
        @subside.destroy!
        render json: { message: I18n.t("administratio.subsidies.deleted") }
      end

      # UNE cellule, avec les validations du formulaire. Le montant se lit
      # strictement (`granted_euros`), une date doit être une date.
      def champ
        field = params[:field].to_s
        return render_error("invalid", :unprocessable_content, field: field, messages: [ "Champ non modifiable" ]) unless CHAMPS.include?(field)
        brut = params[:value].to_s.strip
        if DATES.include?(field)
          date = brut.presence && (Date.iso8601(brut) rescue :invalide)
          if date == :invalide
            @subside.errors.add(field, :invalid)
            return refus(@subside, field: field)
          end
          @subside.assign_attributes(field => date)
        else
          @subside.assign_attributes((field == "granted" ? "granted_euros" : field) => brut)
        end
        return refus(@subside, field: field) unless @subside.save
        render json: { ligne: ::Administratio::SubsidesVue.ligne(@subside.reload) }
      end

      # Relier des tranches (recettes) ou des dépenses : celles de la
      # structure du subside, sans subside encore. Le lien est analytique : il
      # reste libre dans un exercice clôturé (`FISCAL_FREE_ATTRIBUTES`), comme
      # en v1. Une pièce qui refuse quand même est dite, les autres sont reliées.
      def relier
        scope = pieces(params[:sorte]) or return render_error("invalid", :unprocessable_content, messages: [ "Sorte de pièce inconnue" ])
        refusees = []
        reliees = scope.where(id: Array(params[:ids]), subsidy_id: nil, structure_id: @subside.structure_id).to_a.count do |piece|
          piece.update(subsidy: @subside).tap { |ok| refusees << { nom: piece.name.presence || piece.piece_reference, messages: piece.errors.full_messages } unless ok }
        end
        render json: { subside: fiche, message: I18n.t("administratio.subsidies.linked", count: reliees), refus: refusees }
      end

      def detacher
        scope = pieces(params[:sorte]) or return render_error("invalid", :unprocessable_content, messages: [ "Sorte de pièce inconnue" ])
        piece = scope.where(subsidy_id: @subside.id).find(params[:piece_id])
        return refus_piece(piece) unless piece.update(subsidy: nil)
        render json: { subside: fiche, message: I18n.t("administratio.subsidies.unlinked") }
      end

      private

      def trouver = @subside = current_hub.subsidies.find(params[:id])

      def fiche = ::Administratio::SubsidesVue.fiche(@subside.reload)

      def pieces(sorte)
        association = SORTES[sorte.to_s] or return nil
        current_hub.public_send(association)
      end

      def refus(subside, field: nil)
        render_error("invalid", :unprocessable_content, messages: subside.errors.full_messages, field: field,
                                                        champs: subside.errors.to_hash(true).transform_keys(&:to_s))
      end

      # Les champs du formulaire v1 (`subsidy_params`), le montant en euros lu
      # strictement. Une structure, un bailleur, un projet ou un pôle d'un
      # autre hub ne s'accroche à rien : 404.
      def subside_params
        attrs = params.permit(:structure_id, :funder_id, :funder_name, :title, :reference, :project_id, :pole_id, :status, :granted_euros,
                              :decided_on, :period_starts_on, :period_ends_on, :report_due_on, :reported_on, :notes).to_h
        { "structure_id" => current_hub.structures, "funder_id" => current_hub.contacts,
          "project_id" => current_hub.projects, "pole_id" => current_hub.poles }.each do |cle, portee|
          next unless attrs.key?(cle)
          attrs[cle] = attrs[cle].present? ? portee.find(attrs[cle]).id : nil
        end
        attrs.delete("structure_id") if attrs["structure_id"].nil? && attrs.key?("structure_id")
        %w[title reference funder_name notes].each { |k| attrs[k] = attrs[k].to_s.strip if attrs.key?(k) }
        attrs
      end
    end
  end
end
