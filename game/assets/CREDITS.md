# Ressources du stand

- **Personnages et attitudes** : [Microsoft Rocketbox](https://github.com/microsoft/Microsoft-Rocketbox), licence MIT
  (`LICENCE-Rocketbox.md`). Textures réduites, matières refaites.
- **Détonations** : *The Free Firearm Sound Library* de Ben Jaszczak, Brian Nelson, Kevin Heras et Matthew Nanney
  (Still North Media), domaine public CC0 (`LICENCE-sons-CC0.txt`), depuis
  [ce miroir](https://github.com/buddingmonkey/FreeFirearmsSFXLibrary). Tirs réels de Walther PPQ 9 mm, deux micros
  superposés, puis la culasse du même pistolet ; l'écho de chaque lieu est ajouté par calcul.
- **Douilles** : freesound.org, CC0 : [Bouncing Shell Casings](https://freesound.org/s/318964/) de GryffDavid et
  [Bullet casings falling](https://freesound.org/s/834236/) de barryshamir.
- **Parking, ruelle et gare** : panoramas HDR de Greg Zaal, [Poly Haven](https://polyhaven.com), CC0 :
  [Parking Garage](https://polyhaven.com/a/parking_garage), [Cobblestone Street Night](https://polyhaven.com/a/cobblestone_street_night)
  et [Hamburg Hbf](https://polyhaven.com/a/hamburg_hbf). Relief calculé par Metric3D v2 (CC0) ; voyageurs et enseignes de la gare
  effacés avec LaMa (Apache 2.0) ; le parking est assombri pour la nuit.

Les sons sont des WAV ordinaires (48 kHz, stéréo), réutilisables dans n'importe quel moteur.
Pour refaire ces fichiers, dans `tools/assets/` : `build_assets.py` puis `bake_animations.gd` (personnages), `sons.py`, `decors.py`.
