# Sérialisation d'un outil installé sur un projet. Même forme que les entrées de
# `ProjectResource#tools` — un client qui vient d'installer un outil obtient le
# même objet que celui qu'il lira ensuite dans la fiche projet, `root_recording_id`
# compris : de quoi enchaîner un `POST /recordings` (parent_id) sans second appel.
class ToolResource
  include Alba::Resource

  root_key :tool, :tools

  # #825 — `settings` : les réglages PAR INSTANCE (un second Calendrier réglé
  # « événements seuls », un second Chat qui n'abonne personne). L'API est le
  # contrat de toute la constellation : un réglage que l'écran voit et que le
  # CLI ne peut pas lire serait un trou dans ce contrat.
  attributes :id, :kind, :name, :enabled, :root_recording_id, :project_id, :settings
end
