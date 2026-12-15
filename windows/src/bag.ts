// The bag's scene: models exported from the Mac app, lit and finished to
// match it, with the scanned leather grain.

import * as THREE from "three";
import { GLTFLoader } from "three/examples/jsm/loaders/GLTFLoader.js";
import { MeshoptDecoder } from "three/examples/jsm/libs/meshopt_decoder.module.js";
import type { Catalog, Settings, Texture } from "./catalog";

type Role = "leather" | "trim" | "handle" | "interior" | "lining" | "metal" | "edge" | "thread" | "fur";

interface Part {
  role: Role;
  uvScale: number;
  material: THREE.MeshPhysicalMaterial;
  roughSpread: { value: number };
}

interface Scan {
  normal: THREE.Texture;
  rough: THREE.Texture;
  ao: THREE.Texture;
}

export class BagScene {
  readonly renderer: THREE.WebGLRenderer;
  readonly scene = new THREE.Scene();
  readonly camera: THREE.PerspectiveCamera;
  /** Where the bag hangs from (top of the handles). */
  readonly pivot = new THREE.Group();
  /** Scale about the handles for models shared by several sizes. */
  private readonly sized = new THREE.Group();
  /** Squashes and grows about the bottom of the bag. */
  readonly body = new THREE.Group();
  private model: THREE.Object3D | null = null;
  private parts: Part[] = [];
  private loader = new GLTFLoader().setMeshoptDecoder(MeshoptDecoder);
  private textures = new THREE.TextureLoader();
  private scans = new Map<string, Promise<Scan>>();
  private models = new Map<string, THREE.Group>();
  private styleId = "";
  private shadow: THREE.Mesh;

  constructor(
    readonly canvas: HTMLCanvasElement,
    readonly catalog: Catalog,
  ) {
    this.renderer = new THREE.WebGLRenderer({
      canvas,
      alpha: true,
      antialias: true,
      premultipliedAlpha: true,
      // Kept so the pointer can be tested against the last frame at any time.
      preserveDrawingBuffer: true,
      powerPreference: "low-power",
    });
    this.renderer.setClearColor(0x000000, 0);
    this.renderer.outputColorSpace = THREE.SRGBColorSpace;
    this.renderer.toneMapping = THREE.NoToneMapping;
    this.renderer.shadowMap.enabled = true;
    this.renderer.shadowMap.type = THREE.PCFShadowMap;

    const cam = catalog.camera;
    this.camera = new THREE.PerspectiveCamera(cam.fov, catalog.window.width / catalog.window.height, 0.1, 30);
    this.camera.position.fromArray(cam.position);
    this.camera.rotation.x = cam.pitch;

    this.scene.add(this.pivot);
    this.pivot.add(this.sized);
    this.sized.add(this.body);
    this.setUpLights();
    this.shadow = this.makeContactShadow();
  }

  private setUpLights() {
    // As on the Mac: a soft studio environment, a key light from the upper
    // left with soft shadows, a cool rim from behind and a little fill.
    new THREE.TextureLoader().load("environment.png", (env) => {
      env.mapping = THREE.EquirectangularReflectionMapping;
      env.colorSpace = THREE.SRGBColorSpace;
      const pmrem = new THREE.PMREMGenerator(this.renderer);
      this.scene.environment = pmrem.fromEquirectangular(env).texture;
      this.scene.environmentIntensity = this.catalog.environmentIntensity;
      env.dispose();
      pmrem.dispose();
      this.onChange?.();
    });
    // The Mac scene's pivot sits half a unit up; lights are placed relative to it.
    const target = new THREE.Object3D();
    target.position.set(0, -0.3, 0);
    this.scene.add(target);

    const key = new THREE.DirectionalLight(new THREE.Color().setRGB(0.98, 0.98, 1, THREE.SRGBColorSpace), 2.4);
    key.position.set(-3, 4.1, 4.4);
    key.target = target;
    key.castShadow = true;
    key.shadow.mapSize.set(1024, 1024);
    key.shadow.radius = 6;
    key.shadow.bias = -0.0004;
    key.shadow.normalBias = 0.01;
    const s = key.shadow.camera as THREE.OrthographicCamera;
    s.left = s.bottom = -1.4;
    s.right = s.top = 1.4;
    s.near = 0.1;
    s.far = 20;
    this.scene.add(key);

    const rim = new THREE.DirectionalLight(new THREE.Color().setRGB(0.95, 0.97, 1, THREE.SRGBColorSpace), 1.25);
    rim.position.set(3, 2, -4);
    rim.target = target;
    this.scene.add(rim);
    this.scene.add(new THREE.AmbientLight(0xffffff, 0.28));
  }

  onChange?: () => void;

  /** Soft shadow on the "floor" under the bag, as on the Mac. */
  private makeContactShadow() {
    const size = 128;
    const c = document.createElement("canvas");
    c.width = c.height = size;
    const g = c.getContext("2d")!;
    const img = g.createImageData(size, size);
    for (let y = 0; y < size; y++) {
      for (let x = 0; x < size; x++) {
        const dx = ((x + 0.5) / size) * 2 - 1;
        const dy = ((y + 0.5) / size) * 2 - 1;
        const r = Math.min(1, Math.hypot(dx, dy));
        img.data[(y * size + x) * 4 + 3] = Math.pow(1 - r, 2.2) * 0.55 * 255;
      }
    }
    g.putImageData(img, 0, 0);
    const material = new THREE.MeshBasicMaterial({
      map: new THREE.CanvasTexture(c),
      color: 0x000000,
      transparent: true,
      depthWrite: false,
    });
    const mesh = new THREE.Mesh(new THREE.PlaneGeometry(1, 1), material);
    mesh.rotation.x = -Math.PI / 2;
    mesh.renderOrder = -10;
    this.body.add(mesh);
    return mesh;
  }

  // Models

  async setStyle(id: string) {
    if (id === this.styleId) return;
    const style = this.catalog.styles.find((s) => s.id === id) ?? this.catalog.styles[0];
    const model = await this.loadModel(style.model);
    this.styleId = id;
    if (this.model) this.body.remove(this.model);
    this.model = model;
    // Measured on its own, in the model's (pivot's) space.
    model.position.set(0, 0, 0);
    model.updateMatrixWorld(true);
    const box = new THREE.Box3().setFromObject(model, true);
    this.body.add(model);
    this.sized.scale.fromArray(style.modelScale);

    // The body group's origin is the bottom of the bag, so squashes and the
    // hover grow happen about the base, as on the Mac.
    const bottom = box.min.y;
    this.body.position.y = bottom;
    model.position.y = -bottom;
    this.shadow.position.set(0, -0.035, (box.min.z + box.max.z) / 2);
    this.shadow.scale.set((box.max.x - box.min.x) * 1.35, (box.max.z - box.min.z) * 2.2, 1);
  }

  private loadModel(name: string): Promise<THREE.Group> {
    const cached = this.models.get(name);
    if (cached) return Promise.resolve(cached);
    return this.loader.loadAsync(`models/${name}.glb`).then((gltf) => {
      const root = gltf.scene;
      root.traverse((o) => {
        const mesh = o as THREE.Mesh;
        if (!mesh.isMesh) return;
        mesh.castShadow = true;
        mesh.receiveShadow = true;
        mesh.material = this.finish(mesh.material as THREE.MeshStandardMaterial);
      });
      this.models.set(name, root);
      return root;
    });
  }

  /** Replaces exported materials with ones that can be recoloured. */
  private finish(source: THREE.MeshStandardMaterial): THREE.Material {
    const extras = source.userData as { role?: Role; uvScale?: number; unlit?: boolean };
    if (extras.unlit) {
      return new THREE.MeshBasicMaterial({ color: source.color, side: source.side });
    }
    const material = new THREE.MeshPhysicalMaterial({
      color: source.color,
      vertexColors: source.vertexColors,
      metalness: source.metalness,
      roughness: source.roughness,
      side: source.side,
    });
    if (!extras.role) return material;
    const part: Part = { role: extras.role, uvScale: extras.uvScale ?? 1, material, roughSpread: { value: 0 } };
    // Roughness varies with the scan's detail around the leather's own base
    // (the scans store 128 ± 40 per standard deviation), as on the Mac.
    material.onBeforeCompile = (shader) => {
      shader.uniforms.roughSpread = part.roughSpread;
      shader.fragmentShader = shader.fragmentShader
        .replace("#include <common>", "#include <common>\nuniform float roughSpread;")
        .replace(
          "#include <roughnessmap_fragment>",
          `float roughnessFactor = roughness;
#ifdef USE_ROUGHNESSMAP
  vec4 texelRoughness = texture2D( roughnessMap, vRoughnessMapUv );
  roughnessFactor = clamp( roughness + ( texelRoughness.g * 255.0 - 128.0 ) / 40.0 * roughSpread, 0.05, 1.0 );
#endif`,
        );
    };
    material.customProgramCacheKey = () => "birkin-leather";
    this.parts.push(part);
    return material;
  }


  // Leather

  private scan(name: string): Promise<Scan> {
    let scan = this.scans.get(name);
    if (!scan) {
      const load = async (part: string) => {
        const t = await this.textures.loadAsync(`leather/${name}-${part}.jpg`);
        t.wrapS = t.wrapT = THREE.RepeatWrapping;
        t.flipY = false;
        t.colorSpace = THREE.NoColorSpace;
        t.anisotropy = Math.min(8, this.renderer.capabilities.getMaxAnisotropy());
        return t;
      };
      scan = Promise.all([load("normal"), load("rough"), load("ao")]).then(([normal, rough, ao]) => ({ normal, rough, ao }));
      this.scans.set(name, scan);
    }
    return scan;
  }

  /** Each part needs its own copy of a map to tile it at its own scale. */
  private tiled(t: THREE.Texture, repeat: number) {
    const copy = t.clone();
    copy.repeat.set(repeat, repeat);
    // Clones share the image; only the transform differs.
    copy.needsUpdate = true;
    return copy;
  }

  async apply(settings: Settings) {
    const c = this.catalog;
    const leather = c.leathers.find((l) => l.id === settings.leather) ?? c.leathers[0];
    const texture: Texture = c.textures.find((t) => t.id === settings.texture) ?? c.textures[0];
    const hardware = c.hardware.find((h) => h.id === settings.hardware) ?? c.hardware[0];
    const base = hexToRGB(leather.hex);
    const lining = c.textures.find((t) => t.id === "chevre");
    const [scan, liningScan] = await Promise.all([this.scan(texture.scan), this.scan(lining?.scan ?? texture.scan)]);

    for (const p of this.parts) {
      const m = p.material;
      const disposeMaps = () => {
        for (const map of [m.normalMap, m.roughnessMap, m.aoMap]) map?.dispose();
      };
      const leatherMaps = (s: Scan, repeat: number, rough: boolean, ao: boolean) => {
        disposeMaps();
        m.normalMap = this.tiled(s.normal, repeat);
        m.roughnessMap = rough ? this.tiled(s.rough, repeat) : null;
        m.aoMap = ao ? this.tiled(s.ao, repeat) : null;
      };
      const tiling = texture.tiling * p.uvScale;
      switch (p.role) {
        case "leather":
        case "trim":
          setSRGB(m.color, base);
          leatherMaps(scan, tiling, true, true);
          m.normalScale.set(texture.normalIntensity, texture.normalIntensity);
          m.roughness = texture.roughness;
          p.roughSpread.value = texture.roughnessSpread;
          m.aoMapIntensity = texture.occlusion;
          m.clearcoat = Math.max(0.002, texture.clearCoat);
          m.clearcoatRoughness = 0.12;
          m.metalness = 0;
          break;
        case "handle": {
          // Handled leather: dry and matte, deeper grain on the thin rolls.
          setSRGB(m.color, base);
          leatherMaps(scan, tiling, false, true);
          const n = Math.min(1, texture.normalIntensity * 1.9);
          m.normalScale.set(n, n);
          m.roughness = 0.97;
          m.aoMapIntensity = texture.occlusion;
          m.clearcoat = 0;
          m.metalness = 0;
          break;
        }
        case "interior":
          setSRGB(m.color, mix(mix(base, [0.42, 0.38, 0.4], 0.5), [0, 0, 0], 0.3));
          leatherMaps(scan, tiling, false, false);
          m.normalScale.set(texture.normalIntensity * 0.7, texture.normalIntensity * 0.7);
          m.roughness = 0.85;
          m.metalness = 0;
          m.side = THREE.DoubleSide;
          break;
        case "lining":
          // Lined in goatskin of the same colour, a shade deeper, whatever the outside.
          setSRGB(m.color, mix(base, [0, 0, 0], 0.14));
          leatherMaps(liningScan, p.uvScale, false, true);
          m.normalScale.set(0.6, 0.6);
          m.aoMapIntensity = lining?.occlusion ?? 0.2;
          m.roughness = 0.8;
          m.clearcoat = 0;
          m.metalness = 0;
          break;
        case "edge":
          setSRGB(m.color, mix(base, [0, 0, 0], 0.18));
          m.roughness = 0.35;
          m.metalness = 0;
          break;
        case "thread":
          setSRGB(m.color, mix(base, [1, 1, 1], 0.38));
          m.roughness = 0.75;
          m.metalness = 0;
          break;
        case "fur":
          setSRGB(m.color, mix(base, [1, 1, 1], 0.12));
          m.roughness = 1;
          m.metalness = 0;
          break;
        case "metal":
          setSRGB(m.color, hexToRGB(hardware.color));
          m.metalness = 1;
          m.roughness = hardware.roughness;
          break;
      }
      m.needsUpdate = true;
    }
  }

  // Frame

  resize(width: number, height: number, pixelRatio: number) {
    this.renderer.setPixelRatio(pixelRatio);
    this.renderer.setSize(width, height, false);
    this.camera.aspect = width / height;
    this.camera.updateProjectionMatrix();
  }

  render() {
    this.renderer.render(this.scene, this.camera);
  }

  /** Whether the last frame drew anything at this canvas pixel (css px). */
  covers(x: number, y: number): boolean {
    const gl = this.renderer.getContext();
    const ratio = this.renderer.getPixelRatio();
    const px = Math.floor(x * ratio);
    const py = gl.drawingBufferHeight - 1 - Math.floor(y * ratio);
    if (px < 0 || py < 0 || px >= gl.drawingBufferWidth || py >= gl.drawingBufferHeight) return false;
    const out = new Uint8Array(4);
    gl.readPixels(px, py, 1, 1, gl.RGBA, gl.UNSIGNED_BYTE, out);
    // Ignore the faint contact shadow: only the bag itself takes clicks.
    return out[3] > 150;
  }
}

type RGB = [number, number, number];

function hexToRGB(hex: string): RGB {
  const v = parseInt(hex.replace("#", ""), 16);
  return [((v >> 16) & 255) / 255, ((v >> 8) & 255) / 255, (v & 255) / 255];
}

/** Blends in sRGB, like NSColor.blended on the Mac. */
function mix(a: RGB, b: RGB, t: number): RGB {
  return [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t];
}

function setSRGB(color: THREE.Color, rgb: RGB) {
  color.setRGB(rgb[0], rgb[1], rgb[2], THREE.SRGBColorSpace);
}
