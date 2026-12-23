/// Everyday words that say nothing about the person. Latin words under four letters are never counted.
enum YearInReviewCommonWords {
    static let all: Set<String> = Set(
        [english, german, french, spanish, japanese, rude].joined(separator: " ")
            .split(whereSeparator: \.isWhitespace).map(String.init))

    private static let english = """
        able about above across actually after again against ago almost alone along already alright also although always am among
        another anybody anymore anyone anything anyway anywhere apparently around aside away back basically because became become been
        before behind being below beside besides between beyond both bring came cannot certain certainly come comes coming could
        couldnt definitely despite didnt different does doesnt doing done dont down during each either else enough especially even ever every
        everybody everyone everything everywhere exactly except feel few find first five four from further gave gets getting
        give given gives giving goes going gone gonna gotta guess hadnt happen happened happening happens hardly hasnt have havent having
        hello hence here hers herself himself hopefully however indeed inside instead into isnt itself just keep keeps kept kind kinda
        knew know known knows last lately later least less lets like likely little long look looking looks lots made mainly make makes making
        many maybe mean means meant meanwhile might mine more moreover most mostly much must myself nearly need needed needs
        neither never nevertheless next nobody none nothing nowhere obviously often okay once ones only onto other others otherwise
        ought ours ourselves outside over own particular perhaps please possible possibly pretty probably quite rather really
        regarding right said same saying says seem seemed seems seen several shall should shouldnt simply since some somebody somehow
        someone something sometimes somewhere soon sort still stuff such sure take taken takes taking tell than thank thanks that thats their
        theirs them themselves then there therefore theres these they theyre thing things think thinking this those though thought three
        through throughout thus today together told took toward towards tried truly trying under underneath unless until unto upon
        used uses using usually various very wanna want wanted wants wasnt well went were werent what whatever whats when whenever where
        whereas wherever whether which whichever while whoever whole whom whose will with within without wont would wouldnt yeah
        yesterday your youre yours yourself yourselves
        """

    private static let german = """
        aber alle allem allen aller alles allerdings also andere anderem anderen anderer anderes anders auch außer außerdem beide beiden
        beim bereits besonders bestimmt bevor bisschen bist bitte brauche brauchen braucht dabei dadurch dafür dagegen daher dahin damals
        damit danach danke dann daran darauf daraus darf darin darüber darum dass davon davor dazu dein deine deinem deinen deiner denen denn
        dennoch deren deshalb dessen desto deswegen dich diese diesem diesen dieser dieses doch dort durch dürfen eben ebenfalls ebenso
        eher eigentlich einem einen einer eines einfach einige einigen einiger einiges einmal erst etwa etwas euch euer eure falls fast
        ganz ganze ganzen gar geben geht gehen gemacht genau genug gerade gern gerne gesagt gewesen gibt gleich habe haben halt hast hatte
        hatten hätte hätten heißt heute hier hinter ihm ihnen ihre ihrem ihren ihrer immer indem irgendwie irgendwas jede jedem jeden jeder jedes
        jedoch jemand jene jetzt kann kannst kein keine keinem keinen keiner komme kommen kommt konnte könnte könnten können lassen lässt
        machen mache macht manche manchmal mehr mein meine meinem meinen meiner meist meistens mich möchte möchten müssen muss musst
        nach nachdem natürlich neben nein nicht nichts nie niemand noch nochmal nämlich nunmal oben obwohl oder ohne okay richtig sagen
        sagt schon sehr sein seine seinem seinen seiner seit selbst sich sicher sind sobald sodass sogar solche solchen soll sollen sollte sollten
        somit sondern sonst soweit sowie sowohl später statt trotz trotzdem über überhaupt übrigens unser unsere unserem unseren unserer
        unter viel viele vielen vieles vielleicht vom vorher wann warum wäre wären waren wegen weil weiß weiter welche welchem welchen
        welcher welches wenig weniger wenn werde werden wieder will wird wirklich wissen wobei wohl wollen wollte wollten worden wurde wurden
        würde würden während zudem zuerst zum zurück zusammen zwar zwischen
        """

    private static let french = """
        accord afin ailleurs ainsi alors apparemment après assez auquel aura aurait aussi autant autour autre autres auxquels
        avaient avais avait avant avec avez avoir avons beaucoup bien bientôt bonjour bref ceci cela celle celles celui cependant certain
        certaine certaines certains cette ceux chacun chaque chez chose choses combien comme comment contre dans davantage déjà
        depuis derrière dernier dernière devant devoir devrait dire disait disons dois doit doivent donc donner dont duquel durant elle elles encore
        enfin ensemble ensuite entre envers environ étaient étais était étant être eux évidemment exactement façon faire fais faisait
        faisant fait faites falloir faudrait faut finalement font fois fallait genre grâce hier hors ici jamais jusque jusqu juste laquelle
        lequel lesquels leur leurs lors lorsque lui maintenant mais malgré même mêmes merci mettre mieux moins moment
        notamment notre nôtre nous nouveau nulle okay ouais parce pareil parfois parmi partir partout pendant personne petit petite
        peut peuvent peux plein plus plusieurs plutôt point pour pourquoi pourra pourrait pourtant pouvez pouvoir premier première prendre
        près presque puis puisque quand quant quel quelle quelles quels quelque quelques quelqu quoi rien sans sauf savoir selon
        sera serait seront seul seule seulement sinon sois soit sommes sont souvent suis surtout tant tard tellement telle tels toujours tous
        tout toute toutes très trop trouve vais vers veut veux voici voilà voir vois vont votre vôtre voulait voulais voulez vouloir vous vrai vraiment
        aujourd
        """

    private static let spanish = """
        además ahora ahí algo alguien algún alguna algunas alguno algunos allá allí ambos ante antes apenas aquel aquella aquellas aquello
        aquellos aquí asimismo aunque bajo bastante bien buenas bueno buenos cada casi cierta cierto claro como cómo contra cosa cosas creo
        cual cuál cuales cualquier cualquiera cuando cuándo cuanto cuánto cuya cuyo debe deben debería debido decir dejar demás demasiado
        dentro desde después dice dicho dijo dónde donde durante ella ellas ello ellos embargo encima entonces entre eran eras eres esas esos
        esta está estaba estaban estado están estamos estar estas estás este esto estos estoy estuve estuvo fuera fueron gracias
        haber había habían hablar hace hacemos hacen hacer hacia haciendo hago hasta hacía haya hecho hemos hola hubo igual incluso
        jamás junto justo luego manera mejor menos mientras mío mira misma mismas mismo mismos momento mucha muchas mucho muchos nada
        nadie ningún ninguna ninguno nosotros nuestra nuestras nuestro nuestros nunca otra otras otro otros para parece parte pero
        poco pocos podemos poder podría podría poner porque pueda puede pueden puedo pues querer quien quién quienes quiere quiero quizá quizás
        realmente saber sabes según seguro será sería siempre siendo siguiente sino sobre sois solamente solo sólo somos suyo también
        tampoco tanta tanto tener tenemos tenía tengo tenga tiene tienen tienes toda todas todavía todo todos tras tuve tuvo unas unos
        usted ustedes vale vamos varias varios veces verdad vosotros vuestra vuestro
        """

    /// Words written only in hiragana are never counted.
    private static let japanese = """
        自分 私達 私たち 僕達 僕ら 僕たち 俺達 彼女 彼ら 皆さん 皆様 誰か 誰も 何か 何も 何で 何度 何回 何人 今回 今度 前回 次回 毎回 毎日 最近 最初 最後 途中 今日 明日 昨日 今週 来週 先週 今月 来月 今年 去年
        一番 一度 一回 一緒 一応 一旦 一つ 二つ 三つ 一人 二人 全部 全然 全て 全体 普通 結構 多分 本当 本当に 絶対 実際 実は 特に 非常 非常に 場合 場所 感じ 必要 可能 大丈夫 大体 大変 以上 以下 以外 以前 以降 時間 時点 時々 部分 状態
        思い 思う 思っ 思わ 思え 言い 言う 言っ 言わ 言え 行き 行く 行っ 行わ 行い 来る 来た 見て 見る 見た 出る 出来 出来る 出て 使う 使い 使っ 使わ 考え 考える 分かり 分かっ 分かる 分から 知っ 知ら 知り 知る 持っ 持ち 持つ
        入っ 入る 入れ 続け 続い 始め 違い 違う 違っ 同じ 良い 良く 悪い 早く 多い 多く 少し 少ない 次に 為に 事が 有る 無い 無く 無し 致し 頂き 頂い 頂く 下さい 下さ 致します ホント トコ コト モノ ダメ
        """

    private static let rude = """
        shit shitty bullshit fuck fucked fucker fucking bitch bitches asshole bastard cunt dick dickhead damn crap piss pissed slut whore
        porn nigger nigga faggot scheiße scheiß verdammt arschloch fotze hure wichser merde putain connard connasse salope enculé bordel
        mierda joder puta putas puto coño cabrón cabrones pendejo gilipollas クソ セックス 死ね
        """
}
