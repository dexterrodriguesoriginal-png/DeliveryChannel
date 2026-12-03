import { useId, useState } from 'react';
import type { TenantTheme } from '../../../types';
import { themeToTokens } from '../../../lib/theme/themeEngine';
import { systemBarsFromTokens } from '../../../lib/pwa/systemBars';
import { ThemeDialog } from './ThemeDialog';
import { ChevronDown, HelpCircle, Lock, Unlock, Smartphone, Palette, Eye, QrCode, RefreshCw, Image } from 'lucide-react';
import type { BarLocks } from './useThemeDraft';

export function BarSwitches({ enabled, onChange }: { enabled: BarLocks; onChange: (value: BarLocks) => void }) {
  return <div data-testid="bar-protection-card" className="rounded-xl border border-emerald-200 bg-emerald-50 p-5 space-y-3">
    <p className="text-base font-bold text-slate-900">Proteção das barras do celular</p>
    {([{ key: 'status', label: 'Habilitar barra de status' }, { key: 'nav', label: 'Habilitar barra de navegação' }] as const).map(({ key, label }) => <label key={key} className="flex min-h-11 cursor-pointer items-center gap-3 rounded-lg px-2 py-2 text-base font-medium text-slate-800">
      <input type="checkbox" role="switch" className="h-6 w-6 shrink-0 cursor-pointer accent-emerald-700" checked={enabled[key]} onChange={e => onChange({ ...enabled, [key]: e.target.checked })} />
      {enabled[key] ? <Unlock size={18} className="shrink-0 text-emerald-700" aria-hidden="true" /> : <Lock size={18} className="shrink-0 text-emerald-700" aria-hidden="true" />}{label}
    </label>)}
    <p className="text-sm leading-relaxed text-slate-700">Estas barras ficam travadas para você não mudá-las sem querer ao trocar de tema. Ligue o interruptor só se quiser mudar aquela barra.</p>
  </div>;
}
type Explanation = { heading?: string; text: string };
type Topic = { id: string; icon: typeof Image; title: string; description: string; details: Explanation[] };

/** Texto curto que resume o guia (também usado no bloco de treinamento). Entrega 7. */
export const INSTALLED_PARTS_SUMMARY = 'Você pode mudar tudo no aplicativo e a mudança aparece na hora para o cliente, menos duas coisas: a logo, que vira o ícone na tela inicial, e a barra de navegação, a barra de baixo do celular. O Android, sistema do Google, grava essas duas partes quando o cliente instala o aplicativo. Se você mudar a logo ou a barra de navegação depois, o cliente continua comprando normalmente, mas só vê a novidade quando baixar a nova versão ou instalar o aplicativo de novo.';

const topics: Topic[] = [
  {
    id: 'identity', icon: Image, title: '1. Identidade e ícone',
    description: 'Escolha e confirme a logo definitiva. Ela vira o ícone instalado no celular do cliente.',
    details: [
      { heading: 'O que é', text: 'A logo que você confirma em Logotipo e identidade vira o ícone do seu aplicativo na tela inicial do celular do cliente, junto dos outros aplicativos dele. É a primeira coisa que ele vê quando quer pedir de novo.' },
      { heading: 'Por que ela fica gravada', text: 'Quando o cliente instala o aplicativo, o Android, sistema do Google, guarda uma cópia do ícone dentro do celular. Depois disso, quem decide quando trocar esse ícone é o Android, não a sua loja. Por isso, trocar a logo aqui não troca o ícone de quem já instalou na mesma hora.' },
      { heading: 'A tela de abertura', text: 'A tela que aparece por um instante quando o cliente abre o aplicativo é montada com a sua logo e a cor de fundo gravadas na instalação. Por isso ela anda junto com a logo: se a logo mudar, a tela de abertura nova também só aparece para quem baixar a nova versão.' },
      { heading: 'Como escolher bem', text: 'Use uma logo simples, com poucos detalhes, que dê para reconhecer bem pequena. Evite preço, data, telefone ou frase de promoção na logo: isso envelhece rápido e fica gravado no celular do cliente. Deixe uma folga em volta da logo dentro do círculo, porque cada celular recorta o ícone de um jeito (redondo, quadrado com cantos arredondados ou gota).' },
      { heading: 'Para terminar', text: 'Posicione a logo no círculo, confirme a logo e clique em Salvar design. Só depois disso a etapa aparece como concluída no checklist.' },
    ],
  },
  {
    id: 'bars', icon: Smartphone, title: '2. Barras do celular',
    description: 'A barra de status fica no topo e pode acompanhar o app aberto. A barra inferior fica gravada na instalação. Android recente pode impor claro ou escuro.',
    details: [
      { heading: 'Barra de status (a de cima)', text: 'É a faixa do topo com a hora, o sinal e a bateria. Com o aplicativo aberto, a cor dela acompanha o design que você salvou e muda na hora, sem o cliente reinstalar nada.' },
      { heading: 'Barra de navegação (a de baixo)', text: 'É a faixa de baixo com os botões de voltar, início e recentes do Android (ou a linha de gesto). A cor dela fica gravada quando o cliente instala o aplicativo e não muda em tempo real. Para ver uma cor nova, o cliente precisa baixar a nova versão ou instalar de novo.' },
      { heading: 'Por que o aviso âmbar fala das duas barras', text: 'Nos primeiros instantes, enquanto o aplicativo ainda está abrindo, o Android usa as cores gravadas na instalação, inclusive no topo. Depois que a loja carrega, a barra de cima passa a seguir a cor atual. Por isso pedimos cuidado com as duas antes de divulgar, mesmo a de cima acompanhando o aplicativo aberto.' },
      { heading: 'Claro ou escuro do celular', text: 'Alguns celulares com Android mais novo impõem o modo claro ou escuro do sistema e podem clarear ou escurecer a barra de baixo por conta própria. Isso é do aparelho, não da sua loja.' },
      { heading: 'Nossa recomendação', text: 'Para a barra de baixo, prefira branco, preto ou um cinza neutro, como grafite. Cores neutras combinam com qualquer campanha futura e não ficam estranhas quando você trocar o tema interno.' },
    ],
  },
  {
    id: 'themes', icon: Palette, title: '3. Temas e cores internas',
    description: 'Troque o visual interno sem alterar as barras protegidas. Habilite cada switch somente se quiser mudar aquela barra. Prefira cores neutras na barra inferior.',
    details: [
      { heading: 'O que muda na hora', text: 'Cardápio, preços, banners, cards promocionais, fundo da tela, cor dos cartões, cores dos textos e dos botões mudam para o cliente logo depois que você salva. Não precisa reinstalar nada.' },
      { heading: 'Proteção das barras', text: 'Ao experimentar um modelo pronto em Modelos, as barras do celular ficam travadas para você não trocá-las sem querer. Se quiser mudar uma barra, ligue o interruptor dela em Proteção das barras do celular. Os outros detalhes do modelo são aplicados normalmente.' },
      { heading: 'Campanhas sazonais', text: 'Black Friday, Natal ou Dia dos Namorados combinam com banners, cards e cores internas, que você troca e destroca quando quiser. Evite levar a cor da campanha para a logo ou para a barra de baixo, que ficam gravadas no celular.' },
      { heading: 'Cada cor no seu lugar', text: 'Na aba Cores, cada quadradinho pinta uma parte só da vitrine: nome da loja, nome do produto, descrição do produto, texto da barra de pesquisa, botões de categoria e assim por diante. Assim você muda uma coisa sem mexer em outra.' },
    ],
  },
  {
    id: 'preview', icon: Eye, title: '4. Prévia ao vivo',
    description: 'Confira o rascunho no celular de prévia antes de salvar. A prévia respeita as proteções ao experimentar modelos.',
    details: [
      { heading: 'Para que serve', text: 'O celular de prévia mostra como a sua vitrine vai ficar com o rascunho atual, antes de o cliente ver. Nada vai para o cliente enquanto você não clicar em Salvar design.' },
      { heading: 'O que a prévia não mostra', text: 'A prévia é uma ilustração. A aparência real do ícone e das barras depende do modelo do celular, da versão do Android e do modo claro ou escuro do aparelho.' },
      { heading: 'Dica', text: 'Antes de divulgar, abra a loja no seu próprio celular pelo link oficial e confira cardápio, cores e cards como um cliente.' },
    ],
  },
  {
    id: 'share', icon: QrCode, title: '5. Divulgação e QR Code',
    description: 'Depois de salvar, use o QR Code e o link público da sua loja para divulgar o aplicativo aos clientes.',
    details: [
      { heading: 'Quando divulgar', text: 'O melhor momento é depois de concluir as três etapas do checklist: logo confirmada, barras revisadas e prévia vista. Assim, quem instalar já recebe o ícone e a barra de baixo definitivos.' },
      { heading: 'Como divulgar', text: 'Use o QR Code e o link público da loja no balcão, nas embalagens, no Instagram e no WhatsApp. O cliente abre o link, instala o aplicativo e passa a pedir direto da tela inicial.' },
      { heading: 'Se você mudar depois', text: 'Tudo bem. Ninguém perde pedidos: quem já instalou continua comprando normalmente. A diferença é que o ícone e a barra de baixo novos só aparecem para quem baixar a nova versão ou instalar de novo.' },
    ],
  },
  {
    id: 'update', icon: RefreshCw, title: '6. Atualização para clientes antigos',
    description: 'Para ver o novo ícone ou barra inferior, clientes que já instalaram usam Baixar nova versão. Eles continuam comprando normalmente enquanto isso.',
    details: [
      { heading: 'O que o cliente vê', text: 'Quando você salva uma logo ou uma barra de baixo diferente, o cliente que já tem o aplicativo no Android vê o aviso Baixar nova versão. Ele pode tocar no aviso agora ou depois.' },
      { heading: 'Se ele não atualizar', text: 'Ele continua comprando normalmente, com o cardápio, os preços e as promoções atuais. Só o ícone e a barra de baixo continuam os da instalação antiga.' },
      { heading: 'Atualização sozinha', text: 'Em instalações compatíveis, o próprio Android pode atualizar o ícone sozinho em 24 a 72 horas, sem garantia. Quando o endereço do aplicativo muda, isso pode não acontecer, e aí vale o Baixar nova versão.' },
      { heading: 'Ajude seu cliente', text: 'Se fizer uma troca de logo, avise no WhatsApp ou no Instagram: “Atualizamos nosso aplicativo, toque em Baixar nova versão para ver a logo nova”. Mudar no máximo uma vez por ano evita confusão.' },
    ],
  },
];

/** Perguntas frequentes: onde o estabelecimento tira dúvidas sem chamar o suporte. */
export const BRAND_FAQ: { q: string; a: string[] }[] = [
  { q: 'O que muda na hora para o cliente quando eu salvo?', a: ['Quase tudo: cardápio, preços, fotos, banners, cards promocionais, fundo da tela, cor dos cartões, cores dos textos, dos botões e dos ícones da barra de menu do aplicativo. O cliente vê na próxima vez que abrir ou atualizar a loja.'] },
  { q: 'O que não muda na hora?', a: ['Duas coisas: a logo que vira o ícone na tela inicial e a cor da barra de navegação, a de baixo do celular. Junto com a logo vem a tela de abertura, que usa a logo e a cor de fundo gravadas na instalação.'] },
  { q: 'Por que o Android não deixa trocar o ícone na hora?', a: ['Quando o cliente instala, o Android, sistema do Google, grava o ícone e a barra de baixo dentro do celular, como faz com qualquer aplicativo. Depois disso, só o Android decide quando trocar. Não é uma limitação só nossa: nenhum aplicativo instalado pela internet consegue trocar o ícone de quem já instalou na hora que quiser.'] },
  { q: 'Se eu mudar a logo, o cliente para de conseguir comprar?', a: ['Não. Ele continua comprando normalmente, com tudo atualizado: cardápio, preços e promoções. Só o ícone e a barra de baixo ficam os antigos até ele baixar a nova versão.'] },
  { q: 'Como o cliente atualiza para a versão nova?', a: ['No Android, o aplicativo mostra o aviso Baixar nova versão. Ao tocar, ele instala a versão com a logo e a barra novas. Ele também pode remover o aplicativo e instalar de novo pelo link da loja.'] },
  { q: 'Quanto tempo o ícone demora para trocar sozinho?', a: ['Em instalações compatíveis, o Android pode trocar o ícone sozinho em 24 a 72 horas, sem garantia. Em outras, a troca só acontece com Baixar nova versão ou instalando de novo.'] },
  { q: 'A barra de cima (status) também fica gravada?', a: ['Com o aplicativo aberto, a barra de cima segue a cor do design atual e muda na hora. Só nos primeiros instantes da abertura, antes de a loja carregar, o Android usa as cores gravadas na instalação. Por isso o aviso âmbar pede cuidado com as duas barras.'] },
  { q: 'Que cor eu escolho para a barra de baixo?', a: ['Recomendamos branco, preto ou cinza neutro, como grafite. São cores que combinam com qualquer tema ou campanha futura. Lembre que alguns celulares podem impor o modo claro ou escuro do sistema.'] },
  { q: 'Posso fazer tema de Black Friday ou Natal?', a: ['Pode e deve: use banners, cards promocionais e as cores internas, que mudam na hora e voltam quando você quiser. Só evite levar a cor da campanha para a logo e para a barra de baixo.'] },
  { q: 'De quanto em quanto tempo posso mudar a logo?', a: ['Pode mudar quando precisar, mas o ideal é no máximo uma vez por ano. Cada troca faz os clientes antigos verem o aviso Baixar nova versão.'] },
  { q: 'O que é Proteção das barras do celular?', a: ['São dois interruptores que travam a barra de status e a barra de navegação. Com eles desligados, você pode experimentar modelos prontos sem mudar as barras sem querer. Ligue só o da barra que quiser mudar.'] },
  { q: 'Como posicionar a logo no ícone?', a: ['No recorte, arraste a logo e use o zoom até ela ficar bem centralizada no círculo, como numa foto de perfil. Deixe uma folga nas bordas, porque cada celular recorta o ícone de um jeito.'] },
  { q: 'E no iPhone?', a: ['No iPhone, o cliente adiciona a loja à Tela de Início pelo Safari (Compartilhar e depois Adicionar à Tela de Início). Para ver uma logo nova, o caminho mais seguro é remover o atalho e adicionar de novo pelo link da loja. O aviso Baixar nova versão é do Android.'] },
  { q: 'Quando é a melhor hora de divulgar o aplicativo?', a: ['Depois de concluir o checklist: logo confirmada, barras revisadas e prévia vista. Assim quem instalar já recebe a identidade definitiva.'] },
  { q: 'Preciso chamar o suporte para fazer alguma dessas mudanças?', a: ['Não. Tudo é feito por você aqui em Design do App: escolha, confira na prévia e clique em Salvar design.'] },
];

function Toggle({ expanded, controls, onClick, label }: { expanded: boolean; controls: string; onClick: () => void; label: string }) {
  return <button type="button" aria-expanded={expanded} aria-controls={controls} onClick={onClick}
    className="inline-flex items-center gap-1 rounded-lg px-2 py-1 text-xs font-bold text-emerald-800 hover:bg-emerald-50">
    {expanded ? 'Esconder explicação' : 'Ver explicação'}<ChevronDown size={14} aria-hidden="true" className={`transition-transform ${expanded ? 'rotate-180' : ''}`} />
    <span className="sr-only"> sobre {label}</span>
  </button>;
}

export function BrandGuide() {
  const baseId = useId();
  const [openTopics, setOpenTopics] = useState<Set<string>>(() => new Set());
  const [openFaq, setOpenFaq] = useState<Set<number>>(() => new Set());
  const allOpen = openTopics.size === topics.length && openFaq.size === BRAND_FAQ.length;
  const flip = <T,>(set: Set<T>, key: T) => { const next = new Set(set); if (next.has(key)) next.delete(key); else next.add(key); return next; };
  const toggleAll = () => {
    if (allOpen) { setOpenTopics(new Set()); setOpenFaq(new Set()); return; }
    setOpenTopics(new Set(topics.map(topic => topic.id)));
    setOpenFaq(new Set(BRAND_FAQ.map((_, index) => index)));
  };
  return <div className="space-y-5">
    <div className="flex flex-col gap-3 rounded-2xl border border-emerald-200 bg-emerald-50 p-4 sm:flex-row sm:items-start sm:justify-between" data-testid="brand-guide-summary">
      <p className="text-sm leading-relaxed text-slate-700">{INSTALLED_PARTS_SUMMARY}</p>
      <button type="button" className="theme-secondary shrink-0" onClick={toggleAll}>{allOpen ? 'Fechar todas' : 'Abrir todas'}</button>
    </div>
    <div className="grid gap-3 sm:grid-cols-2">
      {topics.map(({ id, icon: Icon, title, description, details }) => {
        const expanded = openTopics.has(id);
        const panelId = `${baseId}-topic-${id}`;
        return <article key={id} data-testid={`brand-topic-${id}`} className={`space-y-2 rounded-xl border bg-white p-4 ${expanded ? 'border-emerald-300 shadow-sm sm:col-span-2' : 'border-slate-200'}`}>
          <span className="flex h-10 w-10 items-center justify-center rounded-xl bg-emerald-50 text-emerald-800"><Icon size={22} /></span>
          <h3 className="text-sm font-bold text-slate-900">{title}</h3>
          <p className="text-xs leading-relaxed text-slate-600">{description}</p>
          <Toggle expanded={expanded} controls={panelId} label={title} onClick={() => setOpenTopics(set => flip(set, id))} />
          {expanded && <div id={panelId} className="space-y-3 border-t border-slate-100 pt-3" data-testid={`brand-topic-${id}-details`}>
            {details.map(item => <div key={item.heading || item.text}>
              {item.heading && <h4 className="text-xs font-bold uppercase tracking-wide text-emerald-800">{item.heading}</h4>}
              <p className="text-sm leading-relaxed text-slate-700">{item.text}</p>
            </div>)}
          </div>}
        </article>;
      })}
    </div>
    <section aria-labelledby={`${baseId}-faq`} className="space-y-2" data-testid="brand-faq">
      <h3 id={`${baseId}-faq`} className="flex items-center gap-2 text-base font-bold text-slate-900"><HelpCircle size={18} className="text-emerald-700" aria-hidden="true" />Perguntas frequentes</h3>
      <p className="text-xs text-slate-600">Tire suas dúvidas aqui, sem precisar chamar o suporte.</p>
      <ul className="space-y-2">
        {BRAND_FAQ.map((item, index) => {
          const expanded = openFaq.has(index);
          const panelId = `${baseId}-faq-${index}`;
          return <li key={item.q} className={`rounded-xl border bg-white ${expanded ? 'border-emerald-300' : 'border-slate-200'}`}>
            <button type="button" aria-expanded={expanded} aria-controls={panelId} onClick={() => setOpenFaq(set => flip(set, index))}
              className="flex w-full items-center justify-between gap-3 px-4 py-3 text-left text-sm font-semibold text-slate-900">
              {item.q}<ChevronDown size={16} aria-hidden="true" className={`shrink-0 text-emerald-700 transition-transform ${expanded ? 'rotate-180' : ''}`} />
            </button>
            {expanded && <div id={panelId} className="space-y-2 px-4 pb-4 text-sm leading-relaxed text-slate-700">{item.a.map(text => <p key={text}>{text}</p>)}</div>}
          </li>;
        })}
      </ul>
    </section>
  </div>;
}

export function BrandGuideDialog({ onClose }: { onClose: () => void }) {
  return <ThemeDialog title="Guia de identidade do app" onClose={onClose}><BrandGuide /></ThemeDialog>;
}

export function BrandIdentityHelp({ draftTheme, savedTheme }: { draftTheme: TenantTheme; savedTheme: TenantTheme }) {
  const [faqOpen, setFaqOpen] = useState(false);
  const identityChanged = (draftTheme.logoUrl || '') !== (savedTheme.logoUrl || '') || systemBarsFromTokens(themeToTokens(draftTheme)).nav !== systemBarsFromTokens(themeToTokens(savedTheme)).nav;
  return <>
    <button type="button" className="theme-secondary theme-attention-pulse" onClick={() => setFaqOpen(true)}>Guia de identidade e atualização</button>
    {identityChanged && <div role="alert" className="rounded-xl border border-amber-200 bg-amber-50 p-3 text-xs text-amber-900">Clientes que já instalaram o app precisarão baixar a nova versão para ver o novo ícone ou barra de navegação. Eles continuam comprando normalmente. <button type="button" className="font-bold underline" onClick={() => setFaqOpen(true)}>Saiba mais</button></div>}
    {faqOpen && <BrandGuideDialog onClose={() => setFaqOpen(false)} />}
  </>;
}
