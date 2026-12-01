# 2026-10-21 — les adresses SECONDAIRES (voir `MemberEmail`) : relire les
# personnes en double, puis les fusionner UNE À UNE.
#
#   bin/rails adresses:doublons
#       Lecture seule : les fiches au même nom sous des adresses différentes.
#
#   bin/rails adresses:fusionner GARDER=a.fontainas@exemple.org ABSORBER=ant.fontainas@exemple.org [OUBLIER=oui]
#       GARDER = l'adresse qui reste PRINCIPALE, même si le compte vit sous
#       l'autre (voir `FusionAdresses`). OUBLIER=oui : l'adresse absorbée ne
#       reste pas en secondaire (boîte fermée).
#       Sans CONFIRM : dit ce qui se passerait, ne touche à rien.
#       Avec CONFIRM=oui-fusionner : fusionne. L'adresse absorbée devient une
#       adresse secondaire CONFIRMÉE de la personne gardée (elle permet de se
#       connecter) ; les notifications restent sur l'adresse gardée. Définitif.
#       Si les DEUX fiches ont un compte, c'est la fusion de comptes (#549) qui
#       tourne, et il faut nommer qui la fait : ACTEUR=m.brasseur@exemple.org.
namespace :adresses do
  desc "Liste les personnes probablement en double (même nom, adresses différentes) — lecture seule"
  task doublons: :environment do
    puts AdressesDoublons.to_text(AdressesDoublons.groupes)
  end

  desc "Fusionne deux fiches d'une même personne (GARDER=… ABSORBER=… [OUBLIER=oui] [CONFIRM=oui-fusionner] [ACTEUR=…])"
  task fusionner: :environment do
    acteur = ENV["ACTEUR"].presence && (User.find_by_any_email(ENV["ACTEUR"]) or abort "ACTEUR : compte introuvable")
    fusion = FusionAdresses.new(garder_email: ENV.fetch("GARDER"), absorber_email: ENV.fetch("ABSORBER"),
                                oublier: ENV["OUBLIER"] == "oui", acteur: acteur)
    puts fusion.description

    if ENV["CONFIRM"] == "oui-fusionner"
      personne = fusion.perform!
      puts "Fait. #{personne.name} : #{personne.all_emails.join(', ')}"
    else
      puts "Rien n'a été modifié. Pour fusionner : ajoute CONFIRM=oui-fusionner."
    end
  rescue FusionAdresses::Error => e
    abort e.message
  end
end
