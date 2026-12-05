import { useEffect, useRef } from 'react';
import Markdown, { type Components } from 'react-markdown';

import type { DetailView as Detail } from 'offlane-core/shared/launcher/views';
import { ViewHeader } from './ViewHeader';

/**
 * Markdown's elements, in the panel's colours. Text only: HTML in it isn't
 * rendered (react-markdown's default), pictures aren't loaded, and a link
 * is shown but leads nowhere, as the panel's page never navigates.
 */
const components: Components = {
  h1: ({ children }) => (
    <h1 className="mt-1 mb-2 text-launcher-large font-semibold">{children}</h1>
  ),
  h2: ({ children }) => (
    <h2 className="mt-4 mb-1.5 text-launcher-heading font-semibold">
      {children}
    </h2>
  ),
  h3: ({ children }) => (
    <h3 className="mt-3 mb-1 text-launcher-body font-semibold">{children}</h3>
  ),
  p: ({ children }) => <p className="my-2">{children}</p>,
  ul: ({ children }) => <ul className="my-2 list-disc pl-5">{children}</ul>,
  ol: ({ children }) => <ol className="my-2 list-decimal pl-5">{children}</ol>,
  li: ({ children }) => <li className="my-1">{children}</li>,
  a: ({ children, href }) => (
    <span title={href} className="underline decoration-launcher-line">
      {children}
    </span>
  ),
  code: ({ children }) => (
    <code className="rounded-launcher-code-css squircle bg-launcher-active px-1 py-0.5 font-mono text-launcher-small">
      {children}
    </code>
  ),
  pre: ({ children }) => (
    <pre className="my-2 overflow-x-auto rounded-launcher-code-block-css squircle bg-launcher-active p-3">
      {children}
    </pre>
  ),
  blockquote: ({ children }) => (
    <blockquote className="my-2 border-l-2 border-launcher-line pl-3 text-launcher-soft">
      {children}
    </blockquote>
  ),
  hr: () => <hr className="my-4 border-launcher-line" />,
};

type DetailViewProps = { view: Detail; onBack: () => void };

/** A page of Markdown, with facts about it at the right. The arrow, page and
 *  space keys scroll it. */
export function DetailView({ view, onBack }: DetailViewProps) {
  const scroller = useRef<HTMLDivElement>(null);
  useEffect(() => scroller.current?.focus(), []);

  return (
    <>
      <ViewHeader onBack={onBack}>
        <h1 className="truncate text-launcher-title font-medium">
          {view.title}
        </h1>
      </ViewHeader>
      <div className="flex min-h-0 flex-1">
        <div
          ref={scroller}
          tabIndex={0}
          aria-label={view.title}
          className="min-w-0 flex-1 overflow-y-auto overscroll-none px-5 pb-6 text-launcher-body leading-relaxed outline-none select-text"
        >
          <Markdown components={components} disallowedElements={['img']}>
            {view.markdown}
          </Markdown>
          {/* As it is: React shows it as text, so nothing in it is markup. */}
          {view.text !== undefined && (
            <pre className="my-2 overflow-x-auto rounded-launcher-code-block-css squircle bg-launcher-active p-3 font-mono text-launcher-small leading-snug break-words whitespace-pre-wrap">
              <code>{view.text}</code>
            </pre>
          )}
        </div>
        {view.metadata && view.metadata.length > 0 && (
          <dl className="w-52 shrink-0 overflow-y-auto border-l border-launcher-line px-4 pb-4 text-launcher-small">
            {view.metadata.map(({ label, value }) => (
              <div key={label} className="py-2">
                <dt className="text-launcher-soft">{label}</dt>
                <dd className="break-words select-text">{value}</dd>
              </div>
            ))}
          </dl>
        )}
      </div>
    </>
  );
}
