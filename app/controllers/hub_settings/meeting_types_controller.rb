module HubSettings
  # ISC-1567 — les TYPES de réunion du hub, dans ses Réglages, et sur chacun ses
  # « Liens utiles ». Admins du hub uniquement (garde de `BaseController`).
  #
  # 2026-11-27 (Michael) — c'est désormais le SEUL endroit où un type se crée,
  # se renomme ou se supprime. Le composer d'événement ne fait plus que choisir
  # parmi les types existants : chacun en créait sans mesurer ce que ça implique
  # (lignée des éditions, « La dernière fois », liens utiles, appel à sujets).
  #
  # Isolation : tout passe par `current_hub.meeting_types` — l'id d'un type d'un
  # autre hub est un 404, comme sur la page publique du type.
  class MeetingTypesController < BaseController
    before_action :set_type, only: %i[show update destroy]

    # Les types sont en React (`/app/hub/reglages/types-reunion`), liens utiles compris :
    # l'écran n'a pas de page par type, la fiche redirige donc vers la liste. Un type d'un
    # autre hub reste un 404 (`set_type` passe avant). Ajouter, renommer, supprimer et les
    # liens (POST, PATCH, DELETE) restent ici ; leurs refus rendent encore ces deux vues.
    def index
      redirige_vers_react
    end

    def show
      redirige_vers_react
    end

    def create
      @new_type = current_hub.meeting_types.build(type_params)
      if @new_type.save
        redirect_to hub_settings_meeting_types_path, notice: t("meeting_types.admin.flash.created", name: @new_type.name)
      else
        load_index
        render :index, status: :unprocessable_content
      end
    end

    # Renommer / décrire le type, et (fil « préparation de réunion ») l'appel à
    # sujets J-7 et le rappel J-5 aux organisateurs, éteints par défaut. Un seul `update`, un seul permit.
    def update
      if @type.update(type_params)
        notice = (type_params.keys - %w[topics_call_enabled organizer_reminder_enabled tasks_reminder_enabled]).empty? ? t("meeting_type_links.admin.topics_call.saved") : t("meeting_types.admin.flash.updated")
        redirect_to hub_settings_meeting_type_path(@type), notice: notice
      else
        @renaming = true
        load_show
        render :show, status: :unprocessable_content
      end
    end

    # Les réunions qui portaient le type restent : elles perdent seulement leur
    # type (`dependent: :nullify`). Ses liens utiles partent avec lui.
    def destroy
      name = @type.name
      @type.destroy!
      redirect_to hub_settings_meeting_types_path, notice: t("meeting_types.admin.flash.destroyed", name: name)
    end

    private

    def set_type
      @type = current_hub.meeting_types.find(params[:id])
    end

    def load_index
      @types = current_hub.meeting_types.order(:name)
      @link_counts = MeetingTypeLink.where(meeting_type_id: @types.select(:id)).group(:meeting_type_id).count
      @event_counts = ScheduleEntry.where(meeting_type_id: @types.select(:id)).group(:meeting_type_id).count
    end

    def load_show
      @links = @type.links.to_a
      @new_link = MeetingTypeLink.new(meeting_type: @type)
      @event_count = @type.schedule_entries.count
    end

    def type_params
      params.require(:meeting_type).permit(:name, :description, :topics_call_enabled, :organizer_reminder_enabled, :tasks_reminder_enabled)
    end
  end
end
