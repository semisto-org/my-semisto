module Api
  module V1
    # v2 : l'Échéancier d'Administratif (A20), pour l'écran React
    # `/app/administration/deadlines`, jumeau de `Administratio::DeadlinesController`.
    #
    #   GET    /my/administration/deadlines?structure_id=&fiscal_year=
    #   POST   /my/administration/deadlines        l'état d'une obligation, ou une échéance propre
    #   PATCH  /my/administration/deadlines/:id    une ligne posée (échéance propre : fait, remise à faire, titre…)
    #   DELETE /my/administration/deadlines/:id    retirer l'état posé, ou supprimer l'échéance propre
    #
    # LA GARDE EST CELLE DE LA v1 : le scope `administratio` croisé avec le grant
    # du hub, et rien hors du hub courant (une structure ou une ligne d'un autre
    # hub : 404 en écriture, la structure par défaut en lecture). Comme en v1,
    # cocher n'est pas réservé aux admins.
    #
    # L'échéancier regarde toujours UNE structure (celle demandée, sinon celle
    # par défaut du hub) et UN exercice (« tous » : l'année en cours, comme la v1).
    # Chaque écriture rend l'échéancier recalculé et le message de la v1.
    class MyAdministratifEcheancierController < Administratio::BaseController
      include ::Administratio::EcranV2

      def index
        structure = structure_demandee || ::Structure.default_for(current_hub)
        annee = exercice_demande || Date.current.year
        render json: { echeancier: cadre(structure, annee).merge(vue(structure, annee).as_json) }
      end

      # Une obligation du catalogue reçoit son état (fait, sans objet, pour un
      # exercice ou pour toujours avec `year` = 0) ; `key` = « custom » ajoute
      # une échéance propre, qui commence « à faire ».
      def create
        structure = current_hub.structures.find(params.require(:structure_id))
        attrs = deadline_params
        deadline =
          if attrs[:key] == ::AdministrativeDeadline::CUSTOM
            current_hub.administrative_deadlines.new(structure: structure, status: "todo")
          else
            current_hub.administrative_deadlines.find_or_initialize_by(
              structure: structure, key: attrs[:key].to_s, year: attrs[:year].to_i, period: attrs[:period].to_s
            )
          end
        deadline.assign_attributes(attrs)
        deadline.notes = deadline.notes.to_s.strip
        deadline.done_by = Current.user if deadline.status == "done"
        enregistrer(deadline, created: deadline.new_record?)
      end

      def update
        deadline = current_hub.administrative_deadlines.find(params[:id])
        deadline.assign_attributes(deadline_params.except(:key, :year, :period))
        deadline.notes = deadline.notes.to_s.strip if deadline.notes_changed?
        deadline.done_by = Current.user if deadline.status_changed? && deadline.status == "done"
        enregistrer(deadline)
      end

      # Retirer l'état posé : l'obligation redevient ce que les données en
      # disent ; une échéance propre disparaît.
      def destroy
        deadline = current_hub.administrative_deadlines.find(params[:id])
        deadline.destroy!
        cle = deadline.custom? ? :deleted : :reopened
        repondre(deadline, I18n.t("administratio.deadlines.flash.#{cle}"))
      end

      private

      def vue(structure, annee)
        accueil = ::Administratio::AccueilVue.new(hub: current_hub, user: Current.user, structure: structure, annee: annee)
        ::Administratio::EcheancierVue.new(structure: structure, annee: annee, accueil: accueil)
      end

      def enregistrer(deadline, created: false)
        if deadline.save
          repondre(deadline, I18n.t("administratio.deadlines.flash.#{flash_key(deadline, created)}"), status: created ? :created : :ok)
        else
          render_error("invalid", :unprocessable_content, messages: deadline.errors.full_messages,
                                                          champs: deadline.errors.to_hash.transform_keys(&:to_s))
        end
      end

      # L'échéancier de l'exercice regardé : celui de la ligne, sauf une
      # exclusion « pour toujours », qui revient à l'exercice passé en `exercice`.
      def repondre(deadline, message, status: :ok)
        annee = deadline.always? ? (annee_valide(params[:fiscal_year]) || Date.current.year) : deadline.year
        render json: { echeancier: vue(deadline.structure, annee).as_json, message: message }, status: status
      end

      def deadline_params
        params.permit(:key, :year, :period, :status, :done_on, :notes, :title, :due_on).to_h.symbolize_keys
      end

      def flash_key(deadline, created)
        return :excluded if deadline.always?
        return :added if deadline.custom? && created
        deadline.status == "todo" ? :reopened : deadline.status
      end
    end
  end
end
