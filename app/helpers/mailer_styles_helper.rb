# #886 — L'IDENTITÉ DE TERRANOVA, EN HTML D'E-MAIL, ÉCRITE UNE FOIS.
#
# Michael, 2026-08-24 : « ces emails sont très basiques, améliore-les et colle
# avec l'UI de Terranova ». Pour beaucoup de membres, l'e-mail est la SEULE
# surface de Terranova qu'ils voient dans la semaine — un e-mail qui ne
# ressemble pas à l'app enseigne que ce sont deux produits.
#
# ── POURQUOI UN HELPER, ET PAS DU CSS ────────────────────────────────────────
# Un e-mail n'est pas une page web. Gmail retire `<style>`, Outlook ignore la
# moitié des propriétés, personne ne charge de feuille externe et le JavaScript
# n'existe pas. Tout se joue en STYLES EN LIGNE — et des styles en ligne, par
# nature, se recopient. C'est exactement ce qui fait qu'une passe suivante en
# réaligne trois sur dix.
#
# D'où ce registre : les vues appellent `tn_mail(:titre)`, jamais un hex. Le
# jour où la palette bouge, elle bouge ici.
#
# ── LES COULEURS ─────────────────────────────────────────────────────────────
# Reprises du thème de l'app (`app/assets/tailwind/application.css`, `@theme`) —
# recopiées en dur ICI et nulle part ailleurs, parce qu'un e-mail ne peut pas
# lire une variable CSS.
#
# Une recopie DÉRIVE : à la relecture de cette PR, six des huit valeurs ne
# correspondaient plus au thème. La famille `loam` était la plus visible — un
# gris-mauve froid (#2b2a33, #4a4753…) là où le thème pose un brun chaud
# (#1b1712, #332d25…). Des e-mails censés « coller avec l'UI » seraient donc
# partis dans une autre palette que l'app.
#
# Le test `gabarit_email_test` LIT maintenant le fichier de thème et compare :
# une recopie qui dérive rend la suite rouge, elle ne se découvre plus à l'œil.
module MailerStylesHelper
  COULEURS = {
    canvas: "#f7f3ea",   # --color-canvas
    carte: "#ffffff",
    encre: "#1b1712",    # --color-loam-900
    texte: "#332d25",    # --color-loam-700
    doux: "#554c3f",     # --color-loam-500
    filet: "#dbd3c9",    # --color-loam-200
    marque: "#5b5781",   # --color-brand-600 (prune)
    marque_clair: "#efedf5",
    alerte: "#7a2518",   # --color-danger-700 (grenade)
    alerte_clair: "#fbeceb",
    feuille: "#2f6334"   # --color-feuille-600
  }.freeze

  POLICE = "-apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif"

  STYLES = {
    # Le cadre : un fond de page, une carte blanche centrée, bornée à 600 px —
    # au-delà, aucun client mobile ne suit.
    page: "margin:0;padding:0;width:100%;background-color:#{COULEURS[:canvas]};" \
          "-webkit-text-size-adjust:100%;",
    # `width:100%` (boucle « emails utiles », 2026-09-27) : l'attribut `width="600"`
    # du layout, que garde Outlook, imposait 600 px à un téléphone de 390 — la
    # carte débordait de 234 px. Le CSS l'emporte sur l'attribut partout où il est
    # lu ; `max-width` reprend la borne.
    carte: "width:100%;max-width:600px;margin:0 auto;background-color:#{COULEURS[:carte]};" \
           "border:1px solid #{COULEURS[:filet]};border-radius:16px;overflow:hidden;",
    entete: "padding:20px 24px;border-bottom:1px solid #{COULEURS[:filet]};",
    # Un lien ou un titre sans espace (une URL collée, un nom de fichier) ne doit
    # pas élargir la carte sur un téléphone : il se coupe.
    corps: "padding:24px;overflow-wrap:break-word;word-wrap:break-word;",
    pied: "padding:16px 24px 24px;border-top:1px solid #{COULEURS[:filet]};" \
          "color:#{COULEURS[:doux]};font-size:12px;line-height:18px;",

    titre: "margin:0 0 8px;font-size:22px;line-height:28px;font-weight:700;color:#{COULEURS[:encre]};",
    intro: "margin:0 0 20px;font-size:15px;line-height:22px;color:#{COULEURS[:texte]};",
    # L'intitulé d'une section : le registre des majuscules espacées de l'app.
    section: "margin:24px 0 8px;font-size:11px;line-height:16px;font-weight:700;" \
             "letter-spacing:1.2px;text-transform:uppercase;color:#{COULEURS[:doux]};",
    ligne: "padding:8px 0;border-bottom:1px solid #{COULEURS[:filet]};font-size:15px;line-height:21px;",
    lien: "color:#{COULEURS[:marque]};text-decoration:underline;font-weight:600;",
    meta: "color:#{COULEURS[:doux]};font-size:13px;",
    retard: "color:#{COULEURS[:alerte]};font-size:13px;font-weight:700;",
    # La pastille de projet — la pilule de l'app, en version e-mail.
    pastille: "display:inline-block;padding:2px 8px;border-radius:16px;" \
              "background-color:#{COULEURS[:marque_clair]};color:#{COULEURS[:marque]};" \
              "font-size:12px;font-weight:600;",
    bouton: "display:inline-block;padding:10px 20px;border-radius:10px;" \
            "background-color:#{COULEURS[:marque]};color:#ffffff;text-decoration:none;" \
            "font-size:14px;font-weight:600;",
    vide: "margin:0;padding:14px 16px;border:1px dashed #{COULEURS[:filet]};border-radius:12px;" \
          "color:#{COULEURS[:doux]};font-size:14px;line-height:20px;"
  }.freeze

  def tn_mail(cle) = STYLES.fetch(cle)

  def tn_mail_couleur(cle) = COULEURS.fetch(cle)

  # Le texte de la police, à poser sur le conteneur : les clients qui ignorent
  # l'héritage la reprennent ligne par ligne, d'où le rappel.
  def tn_mail_police = "font-family:#{POLICE};"
end
