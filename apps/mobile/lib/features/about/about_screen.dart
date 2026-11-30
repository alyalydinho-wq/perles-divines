import 'package:flutter/material.dart';

import '../../core/navigation.dart';
import '../../ui/site.dart';

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return SitePage(
      children: [
        SiteLogo(compact: true, onTap: () => goToSommaire(context)),
        const SiteGap(),
        const _GreenBoldText(
          '"Perles Divines" est un recueil\n'
          'de prières et d\'invocations\n'
          'pour les musulmans Chiites (Ja\'ffari)',
        ),
        const SiteGap(),
        const SiteBlackText(
          'Ceci est une adaptation en français de l\'application\n'
          '"Divine Pearls"\n'
          'de Ejaz Hussain Z. AJANI\n'
          'Qu\'Allah (swt) le récompense pour son travail et sa générosité.',
        ),
        const SiteGap(),
        const SiteBlackText(
          'Que cette humble contribution soit dédiée à l\'Imam de notre temps, Mohammad Mehdi (\'aj), en mémoire de nos defunts.',
        ),
        const SiteGap(),
        const _Portrait('assets/branding/papa.jpg'),
        const SiteBlackText(
          'Marhoum Hajee Firozhoussen\n'
          'GOULAMALY NASSOR\n'
          '(14 aout 1943 - 27 mars 2016)',
        ),
        const SiteGap(),
        const _Portrait('assets/branding/mbp.jpg'),
        const SiteBlackText(
          'Marhoum Hajee Onaly\n'
          'ISSOUFALY DJIVAN\n'
          '(1er juin 1943 - 24 novembre 2016)',
        ),
        const SiteGap(),
        const _SawabBox(
          'Merci de réciter un souré Fatéha\n'
          'pour le Issalé Sawab de :\n\n'
          'Marhoum Hajee Zahid Husain M. AJANI,\n\n'
          'Marhoum Hajee Firozhoussen GOULAMALY NASSOR,\n\n'
          'Marhouma Maléka FIROZHOUSSEN NASSOR,\n\n'
          'Marhoum Hajee Onaly ISSOUFALY DJIVAN,\n\n'
          'Nos grands-Parents,\n\n'
          'et tous les Marhoumines.',
        ),
        const SiteGap(),
        const SiteBlackText('Les ressources proviennent également de :'),
        const SiteBlackText(
          'www.sistani.org\n'
          'www.albouraq.org\n'
          'www.al-misbah.org\n'
          'www.bostani.com\n'
          'www.duas.org\n'
          'www.sibtayn.com\n'
          'www.tanzil.net\n'
          'www.thaqalayn.eu\n'
          'www.ziaraat.com',
        ),
        const SiteGap(),
        const SiteBlackText('Le gujarati est repris du livre'),
        Text(
          '« જન્નતની ચાવીઓ »',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: 'NotoSansGujarati',
            fontFamilyFallback: ['Noto Sans Gujarati', 'Noto Sans'],
            color: context.site.ink,
            fontSize: 18,
            height: 1.8,
          ),
        ),
        const SiteBlackText('compilation de Maulana Rizwanali Palsaniya.'),
        const SiteGap(height: 16),
        const SiteBlackText(
          'D\'autres textes en gujarati sont proposés par G.R. '
          'et offerts par l\'A.S.R. (Association Shia Reunion).',
        ),
        const SiteGap(height: 16),
        const SiteBlackText(
          'Que leurs auteurs\n'
          'soient aussi récompensés.',
        ),
        const SiteGap(),
        const SiteBlackText(
          'Si vous constatez des fautes ou des erreurs, n\'hésitez pas à nous le faire savoir par mail.',
        ),
        const SiteGap(),
        const SiteBlackText(
          'Des mises à jour fréquentes\n'
          'apporteront de nouveaux contenus, InchAllah !',
        ),
        const SiteGap(),
        GestureDetector(
          onTap: () => openExternal(perlesSiteUrl),
          child: const _GreenBoldText('www.perlesdivines.fr'),
        ),
        GestureDetector(
          onTap: () => openMailto(perlesContactEmail),
          child: const _GreenBoldText(perlesContactEmail),
        ),
        const SiteGap(),
        const _GreenBoldText(
          'Malécka & Mamode F. NASSOR\n'
          'Saint André - Réunion\n'
          '© Tous droits réservés.',
        ),
        const SiteGap(),
        const SiteBlackText('Version $appVersion', small: true),
        const SiteGap(),
        SiteButton(
          label: 'Retour au sommaire',
          green: true,
          onTap: () => goToSommaire(context),
        ),
      ],
    );
  }
}

/// Portrait du site (`images/papa.jpg`, `images/mbp.jpg`), cadre arrondi.
class _Portrait extends StatelessWidget {
  const _Portrait(this.asset);

  final String asset;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 214,
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        boxShadow: const [BoxShadow(color: Color(0x80000000), blurRadius: 24)],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Image.asset(
          asset,
          width: 214,
          fit: BoxFit.fitWidth,
          filterQuality: FilterQuality.high,
          errorBuilder: (context, error, stack) =>
              const SizedBox(width: 214, height: 313),
        ),
      ),
    );
  }
}

class _GreenBoldText extends StatelessWidget {
  const _GreenBoldText(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    textAlign: TextAlign.center,
    style: siteText(color: context.site.green, weight: FontWeight.w700),
  );
}

/// Bloc « Issalé Sawab » : cadre noir, texte vert et gras.
class _SawabBox extends StatelessWidget {
  const _SawabBox(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
      decoration: BoxDecoration(
        border: Border.all(color: context.site.ink, width: 2),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: siteText(color: context.site.green, weight: FontWeight.w700),
      ),
    );
  }
}
