module Api
  module V1
    # v2 : une nouvelle du mois en entier, jumelle de l'écran My Semisto
    # `MySemisto::NouvellesController#show`. L'accueil n'en montre que le début
    # (« Lire la suite ») ; ici, tout le message. Seules les nouvelles des QG
    # des hubs de la personne se lisent (`MySemisto::NouvellesDuMois#trouver`),
    # sinon 404, comme partout dans le portail. Lecture seule.
    class MyNewsController < BaseController
      # v2 : ouvert à la session du portail (espace membre), voir BaseController.
      serves_member_session!

      before_action -> { require_scope!(:projecto) }

      def show
        recording = current_member && MySemisto::NouvellesDuMois.new(current_member).trouver(params[:id])
        return render_error("not_found", :not_found) unless recording

        render json: { my_news: {
          id: recording.id,
          title: recording.title,
          published_on: recording.created_at.to_date,
          byline: I18n.t("accueils.membre.nouvelles.par", date: I18n.l(recording.created_at.to_date, format: "%-d %B %Y"), auteur: recording.creator&.display_name),
          body_html: recording.recordable.body.to_s
        } }
      end
    end
  end
end
