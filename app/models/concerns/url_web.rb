# Durcissement : une adresse web saisie par quelqu'un (profil LinkedIn d'un
# contact ou d'un membre) et rendue en lien par l'écran.
#
# Un lien dont l'adresse commence par `javascript:` (ou `data:`) s'exécute au
# clic dans la page : sans contrôle, une fiche devenait un XSS stocké. Deux
# verrous, l'un sans l'autre ne suffit pas :
#   • au MODÈLE (`url_web :linkedin_url`) : vide, ou http(s)://… ; une saisie
#     sans schéma (« www.linkedin.com/in/… ») reçoit `https://`. Contrôlé quand
#     le champ change, pour qu'une ligne ancienne n'empêche pas d'enregistrer
#     le reste de la fiche ;
#   • à l'ÉCRAN (`lien_web`) : on ne fait un lien que d'une adresse http(s),
#     sinon on écrit le texte. C'est ce qui protège les lignes déjà en base.
module UrlWeb
  extend ActiveSupport::Concern

  FORMAT = %r{\Ahttps?://[^\s/?#]+[^\s]*\z}i
  SCHEMA = /\A[a-z][a-z0-9+.-]*:/i

  def self.normaliser(valeur)
    valeur = valeur.to_s.strip
    return valeur if valeur.empty? || valeur.match?(SCHEMA)

    "https://#{valeur.delete_prefix('//')}"
  end

  # Pour une reprise de données : l'adresse normalisée si elle est web, sinon
  # nil (un texte libre ne fait pas échouer toute la ligne importée).
  def self.importable(valeur) = sure(normaliser(valeur))

  # L'adresse si on peut en faire un lien, sinon nil.
  def self.sure(valeur)
    valeur = valeur.to_s.strip
    valeur if valeur.match?(FORMAT)
  end

  class_methods do
    def url_web(*attributs)
      attributs.each do |attribut|
        normalizes attribut, with: ->(valeur) { UrlWeb.normaliser(valeur) }
        # Un formulaire renvoie la valeur ancienne telle quelle : la
        # normalisation la ferait passer pour une saisie neuve, et une ligne
        # ancienne en texte libre bloquerait l'enregistrement de toute la fiche.
        # Renvoyée telle quelle, elle reste telle quelle, et n'est pas contrôlée.
        before_validation do
          if will_save_change_to_attribute?(attribut)
            ancienne = attribute_in_database(attribut)
            # (Réassigner l'ancienne valeur la renormaliserait : on marque
            # seulement le champ inchangé, il n'est ni écrit ni contrôlé.)
            clear_attribute_change(attribut) if ancienne.present? && UrlWeb.normaliser(ancienne) == self[attribut]
          end
        end
        validates attribut, format: { with: FORMAT }, allow_blank: true, if: :"will_save_change_to_#{attribut}?"
      end
    end
  end
end
