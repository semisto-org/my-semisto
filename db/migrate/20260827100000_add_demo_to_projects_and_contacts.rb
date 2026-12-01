class AddDemoToProjectsAndContacts < ActiveRecord::Migration[8.1]
  # #893 — le marqueur de démonstration.
  #
  # Il est en BASE et pas seulement dans le nom parce que c'est la seule forme
  # qui survit à une requête : un préfixe « DÉMO » dans `name` se perd au premier
  # renommage, et un rapport financier ne lit pas les noms. Deux tables le
  # portent, et seulement deux :
  #   • `projects` — le porteur du contenu, d'où tout le reste descend par la
  #     spine (`recordings dependent: :destroy`) ;
  #   • `contacts` — la seule chose que la démo crée qui ne descende PAS d'un
  #     projet. Un faux contact qui traîne dans le CRM finit dans une
  #     newsletter : c'est exactement le risque que l'issue nomme.
  #
  # Index PARTIELS : on ne cherche jamais « les non-démo » (c'est tout le monde),
  # on cherche « les démo » — une poignée de lignes.
  def change
    add_column :projects, :demo, :boolean, default: false, null: false
    add_column :contacts, :demo, :boolean, default: false, null: false

    add_index :projects, :demo, where: "demo", name: "index_projects_on_demo"
    add_index :contacts, :demo, where: "demo", name: "index_contacts_on_demo"
  end
end
