module MySemisto
  # Refonte, étape 4b — une nouvelle du mois en entier. L'accueil membre n'en
  # montre que le début (« Lire la suite ») ; ici, tout le message. Seules les
  # nouvelles des QG de la personne sont lisibles — sinon 404, comme partout
  # dans le portail.
  class NouvellesController < BaseController
    def show
      @nouvelle = MySemisto::NouvellesDuMois.new(current_member).trouver(params[:id])
      raise ActiveRecord::RecordNotFound unless @nouvelle
    end
  end
end
