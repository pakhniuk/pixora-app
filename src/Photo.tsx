import type { ReactNode } from 'react';
import { Sparkles } from 'lucide-react';
import { bestShot, type PhotoGroup, type Shot } from './library';

export function Photo({
  group,
  shot = bestShot(group),
  className = '',
  children,
}: {
  group: PhotoGroup;
  shot?: Shot;
  className?: string;
  children?: ReactNode;
}) {
  return (
    <div className={`photo ${group.source === 'folder' ? 'local-photo' : ''} ${className}`}>
      <img
        src={shot.image || group.image}
        alt={`${shot.fileName || group.imageDescription} — photo ${group.shots.indexOf(shot) + 1}`}
        style={{
          objectPosition: shot.position,
          transform: `scale(${shot.zoom})`,
          filter: `brightness(${shot.brightness})`,
        }}
        draggable={false}
      />
      {children}
    </div>
  );
}

export function BestShot({
  small = false,
  local = false,
  demo = false,
}: {
  small?: boolean;
  local?: boolean;
  demo?: boolean;
}) {
  return (
    <span className={`best-shot${small ? ' small' : ''}`}>
      <Sparkles size={small ? 12 : 14} aria-hidden="true" />
      {local ? 'Suggested' : 'Best shot'}
      {!small && (
        <span className="ai-label">{demo ? 'Demo pick' : local ? 'Local pick' : 'AI pick'}</span>
      )}
    </span>
  );
}
