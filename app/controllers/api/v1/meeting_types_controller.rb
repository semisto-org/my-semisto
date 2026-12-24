module Api
  module V1
    # T10 Réunions (ISC-834/822, #997) — LA PAGE DU TYPE, par l'API.
    #
    # Le miroir exact de l'écran : les éditions d'une réunion récurrente avec le
    # taux de complétion de leurs actions, et le registre des décisions agrégé.
    # Le calcul est LE MÊME (`MeetingTypeLedger`) — deux comptes qui
    # divergeraient vaudraient moins que pas de compte du tout — et la borne
    # d'accès aussi : les éditions listées sont celles que le PORTEUR DU JETON
    # peut voir, jamais celles qui existent.
    #
    # Écriture (2026-11-27, Michael) : créer, renommer, supprimer un type se
    # fait ICI ou dans les Réglages du hub, admins du hub seulement (403
    # forbidden). Un événement ne fait plus que CHOISIR un type existant.
    class MeetingTypesController < BaseController
      before_action { require_scope!(:projecto) }
      before_action :require_api_admin!, only: %i[create update destroy]

      def index
        types = current_hub.meeting_types.includes(:links).order(:name)
        render json: { meeting_types: types.map { |t| base(t) } }
      end

      def show
        type = current_hub.meeting_types.find(params[:id])
        ledger = MeetingTypeLedger.for(type: type, viewer: Current.user)
        render json: { meeting_type: base(type).merge(
          total_actions: ledger.total_actions,
          settled_actions: ledger.settled_actions,
          editions: ledger.editions.map { |e| serialize_edition(e) },
          # Le registre à plat, prêt à lire : chaque décision garde SON édition
          # et SA date — une décision sans sa date n'est opposable à personne.
          decisions: ledger.decisions_register.flat_map { |e|
            e.lines.map { |ligne|
              { recording_id: e.recording.id, edition_title: e.recording.title,
                starts_at: e.entry.starts_at, decision: ligne.text,
                # Consignée au registre (nil : lue dans le compte rendu), et
                # remplacée depuis par une autre.
                id: ligne.record&.id, superseded: ligne.record&.superseded_by_id.present? }
            }
          }
        ) }
      end

      def create
        type = current_hub.meeting_types.create!(type_params)
        render json: { meeting_type: base(type) }, status: :created
      end

      # `name`, `description` et `topics_call_enabled` (l'appel à sujets J-7,
      # éteint par défaut), admins du hub. `topics_call_enabled` peut voyager à
      # la racine du corps.
      def update
        type = current_hub.meeting_types.find(params[:id])
        type.update!(type_params)
        render json: { meeting_type: base(type) }
      end

      # Les événements restent : ils perdent seulement leur type (`nullify`).
      def destroy
        current_hub.meeting_types.find(params[:id]).destroy!
        head :no_content
      end

      private

      def type_params
        attrs = params.fetch(:meeting_type, {}).permit(:name, :description, :topics_call_enabled, :organizer_reminder_enabled, :tasks_reminder_enabled).to_h
        %w[topics_call_enabled organizer_reminder_enabled tasks_reminder_enabled].each { |k| attrs[k] = params[k] if params.key?(k) }
        raise ActionController::ParameterMissing, :meeting_type if attrs.empty?
        attrs
      end

      # ISC-1569 — les « Liens utiles » voyagent avec le type, index ET détail :
      # c'est ce que la fiche de chaque réunion de ce type affiche. `internal` dit
      # ce que l'écran en fait (même onglet ou nouvel onglet).
      def base(type)
        { id: type.id, name: type.name, description: type.description,
          topics_call_enabled: type.topics_call_enabled,
          organizer_reminder_enabled: type.organizer_reminder_enabled,
          tasks_reminder_enabled: type.tasks_reminder_enabled,
          links: type.links.map { |l| MeetingTypeLinksController.serialize(l, request.host) } }
      end

      def serialize_edition(edition)
        { recording_id: edition.recording.id,
          schedule_entry_id: edition.entry.id,
          title: edition.recording.title,
          starts_at: edition.entry.starts_at,
          meeting_started_at: edition.entry.meeting_started_at,
          meeting_ended_at: edition.entry.meeting_ended_at,
          actions_total: edition.total,
          actions_settled: edition.settled,
          actions_outstanding: edition.outstanding,
          completion_percent: edition.percent,
          decisions: edition.decisions,
          # Le résumé du compte rendu (Michael, 2026-12-16), sous le lien de
          # l'édition. Absent : rien ne s'affiche.
          recap_summary: edition.entry.recap_summary.presence }
      end
    end
  end
end
