module HubSettings
  # « Change message categories » — leur écran d'Adminland.
  #
  # Les catégories choisies ici valent pour les PROCHAINS projets : « Changes you
  # make below won't apply to existing projects or project templates. » Un projet
  # déjà créé garde les siennes, et peut toujours en ajouter localement depuis son
  # message board.
  class MessageCategoriesController < BaseController
    def index
      return redirige_vers_react
      @categories = current_hub.seed_message_categories
      @personnalise = current_hub.custom_message_categories?
    end

    def update
      # La liste s'édite EN BLOC : elle vaut par son ordre autant que par son
      # contenu, et un remplacement atomique évite les états intermédiaires.
      entries = params[:names].to_a.each_with_index.map do |nom, i|
        { name: nom, emoji: params[:emojis].to_a[i] }
      end
      current_hub.replace_message_categories!(entries)
      redirect_to hub_settings_message_categories_path, notice: t("ui.message_categories_saved")
    end

    # Revenir aux cinq d'origine : sans ce geste, une liste vidée par erreur ne se
    # récupérerait qu'en base.
    def destroy
      current_hub.update!(default_message_categories: [])
      redirect_to hub_settings_message_categories_path, notice: t("ui.message_categories_reset")
    end
  end
end
