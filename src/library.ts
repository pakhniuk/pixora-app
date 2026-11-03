export type Shot = {
  id: string;
  position: string;
  zoom: number;
  brightness: number;
  size: number;
  image?: string;
  fileName?: string;
  relativePath?: string;
  sha256?: string;
};

export type PhotoGroup = {
  id: string;
  title: string;
  date: string;
  shortDate: string;
  location: string;
  image: string;
  imageDescription: string;
  reason: string;
  shots: Shot[];
  source?: 'folder';
  bestShotId?: string;
  aiReview?: {
    model: string;
    reason: string;
    confidence: 'high' | 'medium' | 'low';
    analyzedAt: string;
  };
};

export function bestShot(group: PhotoGroup): Shot {
  return group.shots.find(shot => shot.id === group.bestShotId) || group.shots[0];
}

function shots(prefix: string, count: number, size: number): Shot[] {
  return Array.from({ length: count }, (_, index) => ({
    id: `${prefix}-${index + 1}`,
    position: [`50% 50%`, `39% 50%`, `65% 55%`, `50% 37%`, `40% 63%`][index],
    zoom: [1, 1.13, 1.08, 1.19, 1.05][index],
    brightness: [1, 0.94, 1.06, 0.91, 1.03][index],
    size: Number((size + index * 0.1).toFixed(1)),
  }));
}

// Demo photos use different crops of one source image per group.
// The Best shot and explanation are curated examples, not live AI analysis.
export const groups: PhotoGroup[] = [
  {
    id: 'by-the-lake',
    title: 'By the lake',
    date: 'Today, 2:32 PM',
    shortDate: 'Today',
    location: 'A quiet afternoon',
    image: '/photos/lake.jpg',
    imageDescription: 'Mountain peaks reflected in a still alpine lake',
    reason:
      'Sharper mountain details, balanced light, and a little more room around the reflection.',
    shots: shots('lake', 4, 4.1),
  },
  {
    id: 'evening-walk',
    title: 'Evening walk',
    date: 'Yesterday, 6:15 PM',
    shortDate: 'Yesterday',
    location: 'The scenic route home',
    image: '/photos/forest.jpg',
    imageDescription: 'Sunlight finding its way through a green forest',
    reason: 'Clearer detail in the trees and more even light through the canopy.',
    shots: shots('forest', 5, 3.6),
  },
  {
    id: 'mountain-weekend',
    title: 'Mountain weekend',
    date: 'Oct 24, 11:06 AM',
    shortDate: 'Oct 24',
    location: 'Worth the climb',
    image: '/photos/mountain.jpg',
    imageDescription: 'A dramatic mountain peak beneath a soft blue sky',
    reason: 'A sharper peak, natural exposure, and a more balanced composition.',
    shots: shots('mountain', 3, 5),
  },
];

export type LibraryState = {
  version: 1;
  kept: Record<string, string[]>;
  reviewed: string[];
  manuallyEdited?: string[];
};

export const STORAGE_KEY = 'pixora-library-v1';

export function freshLibrary(collection: PhotoGroup[] = groups): LibraryState {
  return {
    version: 1,
    kept: Object.fromEntries(collection.map(group => [group.id, [bestShot(group).id]])),
    reviewed: [],
  };
}

export function loadLibrary(): LibraryState {
  try {
    const saved: unknown = JSON.parse(localStorage.getItem(STORAGE_KEY) || 'null');
    if (!saved || typeof saved !== 'object') return freshLibrary();
    const value = saved as Partial<LibraryState>;
    if (value.version !== 1 || !value.kept || !Array.isArray(value.reviewed)) return freshLibrary();
    const kept = Object.fromEntries(
      groups.map(group => {
        const ids = value.kept?.[group.id];
        return [
          group.id,
          Array.isArray(ids)
            ? [...new Set(ids.filter(id => group.shots.some(shot => shot.id === id)))]
            : [group.shots[0].id],
        ];
      }),
    );
    return {
      version: 1,
      kept,
      reviewed: value.reviewed.filter(
        id => groups.some(group => group.id === id) && kept[id].length > 0,
      ),
      manuallyEdited:
        value.manuallyEdited?.filter(id => groups.some(group => group.id === id)) || [],
    };
  } catch {
    return freshLibrary();
  }
}

export function removableSize(group: PhotoGroup, kept: string[]) {
  return group.shots.reduce((sum, shot) => (kept.includes(shot.id) ? sum : sum + shot.size), 0);
}

export const formatSize = (size: number) =>
  size > 0 && size < 0.1
    ? `${Math.max(1, Math.round(size * 1024))} KB`
    : `${size.toLocaleString('en-US', { maximumFractionDigits: 1 })} MB`;
export const photoCount = (count: number) => `${count} photo${count === 1 ? '' : 's'}`;
