require "test_helper"

# ISC-318 — le scan anti-chaîne-en-dur qui rend ISC-36 probeable : « aucune
# chaîne en dur » n'était prouvé par rien. Ce test échoue si une vue contient
# du TEXTE VISIBLE écrit en dur (texte entre balises, hors ERB) qui n'est pas
# dans la liste d'exceptions déclarée ci-dessous.
#
# Ce que le scan regarde : le texte rendu entre balises HTML. Ce qu'il ne
# regarde PAS (v1, périmètre déclaré) : le ruby des tags ERB (un
# `<%= "Hello" %>` passerait — mais il se voit en revue), et les attributs
# visibles (placeholder/title/aria-label) — couverts par la purge #248 et la
# revue. Le parseur respecte les guillemets d'attributs : un `dragover->x#y`
# contient un `>` qui fermerait naïvement la balise.
class I18nHardcodedLintTest < ActiveSupport::TestCase
  # Littéraux AUTORISÉS, déclarés un à un (valeur exacte après normalisation
  # des espaces). Trois familles, et rien d'autre :
  #   • noms propres et marques — ils ne se traduisent pas ;
  #   • unités et symboles — « km » est du SI, pas du français ;
  #   • adresses techniques (email de contact affiché tel quel).
  LITTERAUX_AUTORISES = [
    "Semisto",                  # marque (sidebar My Semisto)
    "Wikipédia",                # nom propre (lien fiche genre Planto)
    "LinkedIn",                 # nom propre (fiche contact)
    "formations@semisto.org",   # adresse de contact affichée (inscription publique)
    "km",                       # unité SI (mileage claims)
    "cm",                       # unité SI (profondeur d'un échantillon de sol)
    "km ×",                     # unité × multiplicateur (détail frais km)
    "KM- ·",                    # préfixe de numéro de note de frais + puce
    "&lt; &gt;",                # chevrons échappés autour de l'expéditeur (forward)
    "&times;",                 # symbole × (croix de retrait d'un pack)
    "Terranova",               # marque (lien retour de l'éditeur Conception)
    "WalOnMap",                # nom propre du géoportail wallon (badge des calques)
    "Stripe"                   # nom propre du prestataire (pastille d'un paiement, fiche d'inscription)
  ].freeze

  test "aucune vue ne rend de texte en dur hors exceptions déclarées" do
    coupables = []
    Dir.glob(Rails.root.join("app/views/**/*.erb")).sort.each do |f|
      next if f.end_with?(".json.erb") # manifest PWA : des clés JSON, pas un écran
      s = File.read(f)
      s = s.gsub(/<%#.*?%>/m, " ")               # commentaires ERB
      s = s.gsub(/<%=?-?.*?-?%>/m, " ")          # tags ERB (leur ruby n'est pas du texte rendu)
      s = s.gsub(%r{<style.*?</style>}m, " ")    # CSS embarqué (feuille imprimable)
      s = s.gsub(%r{<script.*?</script>}m, " ")  # JS embarqué
      s = s.gsub(/<(?:[^>"']|"[^"]*"|'[^']*')*>/m, "\n")
      s.split("\n").each do |run|
        t = run.strip.gsub(/\s+/, " ")
        next if t.empty?
        next unless t =~ /[[:alpha:]]{2,}/
        next if LITTERAUX_AUTORISES.include?(t)
        coupables << "#{Pathname(f).relative_path_from(Rails.root)} : « #{t[0, 70]} »"
      end
    end

    assert_empty coupables, <<~MSG
      #{coupables.size} texte(s) en dur dans les vues — passe-les par I18n (t(...))
      ou, si c'est un nom propre/une unité, déclare-les dans LITTERAUX_AUTORISES :
      #{coupables.join("\n")}
    MSG
  end
end
