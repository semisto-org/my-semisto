# Boucle « emails utiles » (2026-09-27) — la phrase d'une ligne du résumé
# quotidien : « Julie et Paul ont terminé », « Camille a ajouté 94 espèces à ».
# Partagée par le HTML et le texte du mail : deux copies de la même grammaire
# auraient fini par dire deux choses différentes.
module DigestMailHelper
  # Trois noms, puis « et N autres » : au-delà, une ligne d'activité devient une
  # liste de présence.
  ACTEURS_NOMMES = 3

  def digest_acteurs(actors)
    noms = actors.map(&:display_name)
    return noms.to_sentence if noms.size <= ACTEURS_NOMMES

    gardes = noms.first(ACTEURS_NOMMES - 1)
    (gardes + [ t("mailers.digest.acteurs_autres", count: noms.size - gardes.size) ]).to_sentence
  end

  # Le verbe s'accorde aux acteurs ; les objets d'un repli (« 94 espèces ») se
  # comptent à part, d'où les deux `count`.
  def digest_verbe(ligne)
    famille = ligne.action.sub(/_(added|changed)\z/, "")
    objets = t("mailers.digest.objets.#{famille}", count: ligne.count, default: "")
    t("mailers.digest.actions.#{ligne.action}", count: [ ligne.actors.size, 1 ].max, objets: objets)
  end

  def digest_titre(recording)
    recording.title.presence || recordable_label(recording.recordable_type)
  end
end
