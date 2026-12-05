import { render, screen } from '@testing-library/react';
import { describe, expect, it } from 'vitest';
import { Markdown, safeHref } from './Markdown';

describe('the description’s markdown', () => {
  it('renders the common blocks and inline marks', () => {
    const { container } = render(
      <Markdown source={'## Why\n\nThe dates were **UTC**, now `Europe/Paris`.\n\n- one\n- two\n\n```\ncode <b>\n```'} />,
    );
    expect(screen.getByText('Why')).toBeInTheDocument();
    expect(container.querySelector('strong')).toHaveTextContent('UTC');
    expect(container.querySelector('code.dev-md__code')).toHaveTextContent('Europe/Paris');
    expect(container.querySelectorAll('li')).toHaveLength(2);
    expect(container.querySelector('pre')).toHaveTextContent('code <b>');
  });

  it('opens links in a new tab, with noopener', () => {
    render(<Markdown source={'See [the run](https://github.com/acme/widgets/actions/runs/1) and https://example.com/a.'} />);
    const link = screen.getByRole('link', { name: 'the run' });
    expect(link).toHaveAttribute('href', 'https://github.com/acme/widgets/actions/runs/1');
    expect(link).toHaveAttribute('target', '_blank');
    expect(link).toHaveAttribute('rel', 'noopener noreferrer');
    expect(screen.getByRole('link', { name: 'https://example.com/a' })).toHaveAttribute('target', '_blank');
  });

  it('never makes a javascript: or data: link, and keeps raw HTML as text', () => {
    const { container } = render(
      <Markdown source={'[click](javascript:alert(1)) [img](data:text/html,x) <script>alert(1)</script> <img src=x onerror=alert(1)>'} />,
    );
    expect(screen.queryAllByRole('link')).toHaveLength(0);
    expect(container.querySelector('script, img')).toBeNull();
    expect(container).toHaveTextContent('<script>alert(1)</script>');
    expect(safeHref('JaVaScRiPt:alert(1)')).toBeNull();
    expect(safeHref('mailto:a@b.c')).toBe('mailto:a@b.c');
  });
});
