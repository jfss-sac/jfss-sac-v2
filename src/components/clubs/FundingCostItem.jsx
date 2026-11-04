import { useLayoutEffect, useRef, useState } from "react";
import { SafeExternalLink } from "../ui/SafeExternalLink";
import { splitFundingItemText } from "../../utils/clubFunding";

function ExpandableFundingItem({ item }) {
  const itemRef = useRef(null);
  const [expanded, setExpanded] = useState(false);
  const [overflows, setOverflows] = useState(false);
  const parts = splitFundingItemText(item);
  const hasLink = parts.some((part) => part.type === "url");
  const collapsed = hasLink && !expanded;

  useLayoutEffect(() => {
    const element = itemRef.current;
    if (!element || !collapsed) return undefined;

    function measure() {
      setOverflows(element.scrollWidth > element.clientWidth + 1);
    }

    measure();
    const observer = new ResizeObserver(measure);
    observer.observe(element);
    if (element.parentElement) observer.observe(element.parentElement);
    return () => observer.disconnect();
  }, [collapsed, item]);

  return (
    <div className="funding-review-row__item">
      <div
        ref={itemRef}
        className={
          collapsed
            ? "funding-review-item is-collapsed"
            : "funding-review-item is-expanded"
        }
      >
        {parts.map((part, index) =>
          part.type === "url" ? (
            <SafeExternalLink
              key={`${part.value}-${index}`}
              href={part.value}
              className="text-link"
              fallback={part.value}
            >
              {part.value}
            </SafeExternalLink>
          ) : (
            <span key={`text-${index}`}>{part.value}</span>
          ),
        )}
      </div>
      {hasLink && (expanded || overflows) ? (
        <button
          type="button"
          className="funding-review-link__toggle"
          aria-expanded={expanded}
          onClick={() => setExpanded((current) => !current)}
        >
          {expanded ? "See less" : "See more"}
        </button>
      ) : null}
    </div>
  );
}

export function FundingCostItem({ item }) {
  return <ExpandableFundingItem item={item} />;
}
