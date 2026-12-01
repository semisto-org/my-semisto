module HubSettings
  # ISC-1567 — ajouter, corriger, retirer et ordonner les « Liens utiles » d'un
  # type de réunion. Chaque geste revient sur la page du type : c'est là qu'on
  # voit la liste telle que la fiche de réunion la montrera.
  #
  # Le type est cherché dans le hub courant, le lien dans CE type : un lien d'un
  # autre hub — ou d'un autre type du même hub — est un 404, jamais une écriture.
  class MeetingTypeLinksController < BaseController
    before_action :set_type
    before_action :set_link, only: %i[update destroy move]

    def create
      link = @type.links.build(link_params)
      if link.save
        redirect_to hub_settings_meeting_type_path(@type), notice: t("meeting_type_links.flash.added")
      else
        render_show_with(new_link: link)
      end
    end

    def update
      if @link.update(link_params)
        redirect_to hub_settings_meeting_type_path(@type), notice: t("meeting_type_links.flash.updated")
      else
        render_show_with(editing: @link)
      end
    end

    def destroy
      @link.destroy!
      redirect_to hub_settings_meeting_type_path(@type), notice: t("meeting_type_links.flash.removed")
    end

    def move
      @link.move!(params[:direction])
      redirect_to hub_settings_meeting_type_path(@type)
    end

    private

    def set_type
      @type = current_hub.meeting_types.find(params[:meeting_type_id])
    end

    def set_link
      @link = @type.links.find(params[:id])
    end

    def link_params
      params.require(:meeting_type_link).permit(:label, :url)
    end

    # Une saisie refusée se relit SUR la page du type, avec son message et ce
    # qu'on avait tapé — pas après une redirection qui l'aurait perdu.
    def render_show_with(new_link: nil, editing: nil)
      @links = @type.links.reload.to_a
      @links.map! { |l| editing && l.id == editing.id ? editing : l }
      @editing_id = editing&.id
      @new_link = new_link || MeetingTypeLink.new(meeting_type: @type)
      render "hub_settings/meeting_types/show", status: :unprocessable_entity
    end
  end
end
