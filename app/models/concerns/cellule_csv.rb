# Une cellule d'export CSV qui ne s'exécute pas à l'ouverture dans un tableur
# (injection de formule) : un texte qui commence par = + - @, une tabulation ou
# un retour chariot est préfixé d'une apostrophe, que le tableur lit comme
# « ceci est du texte ». Partagé par les exports des Contacts et de « Mes heures ».
#
# Un numéro de téléphone (« +32 470 ... », chiffres et ponctuation seulement)
# ne peut appeler aucune fonction : il reste tel quel.
module CelluleCsv
  module_function

  def sans_formule(value)
    text = value.to_s
    return text if text.match?(%r{\A\+[\d\s().\/-]+\z})

    text.match?(/\A[=+\-@\t\r]/) ? "'#{text}" : text
  end
end
