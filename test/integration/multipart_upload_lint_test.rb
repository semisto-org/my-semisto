require "test_helper"

# Cliquet posé le 2026-08-11, après un défaut SILENCIEUX en production : le fond
# de plan ne s'attachait jamais, sans erreur ni log.
#
# La cause : `form_with` ne pose l'encodage `multipart/form-data` TOUT SEUL que
# si le champ fichier vient du CONSTRUCTEUR de formulaire (`f.file_field`).
# Avec `file_field_tag` — un tag nu — Rails ne peut pas le deviner. Le
# formulaire part alors en `application/x-www-form-urlencoded` et le navigateur
# n'envoie que le NOM du fichier : le serveur reçoit un paramètre absent, et
# ActiveStorage n'attache rien. Rien ne proteste, nulle part.
#
# La règle est donc : une vue qui rend un `file_field_tag` DÉCLARE `multipart`.
class MultipartUploadLintTest < ActiveSupport::TestCase
  # Vues qui rendent un champ fichier SANS avoir besoin de le déclarer, avec
  # leur raison. Vide aujourd'hui — et c'est le but.
  EXCEPTIONS = {}.freeze

  test "toute vue qui rend un file_field_tag déclare multipart" do
    coupables = Dir.glob(Rails.root.join("app/views/**/*.erb")).sort.filter_map do |chemin|
      source = File.read(chemin)
      next unless source.include?("file_field_tag")
      next if source.include?("multipart")

      relatif = chemin.sub("#{Rails.root}/", "")
      next if EXCEPTIONS.key?(relatif)
      relatif
    end

    assert_empty coupables, <<~MSG
      ces vues envoient un champ fichier dans un formulaire NON multipart :
      #{coupables.join("\n")}

      Le navigateur n'y transmettra que le nom du fichier, sans erreur visible.
      Remède : `form_with …, multipart: true`, ou un champ du constructeur
      (`f.file_field`) que Rails sait détecter.
    MSG
  end
end
