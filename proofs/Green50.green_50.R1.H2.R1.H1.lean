import OMAReductions.R_Green50_green_50_R1_H2_R1

-- Step Green50.green_50.R1.H2.R1.H1
-- Shorter proof by @congwen-dotcom
open scoped Pointwise
open Finset
open OMA.R_Green50_green_50_R1_H2_R1

private theorem lift_sum {m n : ℕ} (j : 𝔽₂ m →ₗ[ZMod 2] 𝔽₂ n)
    (A : Finset (𝔽₂ n)) (B : Finset (𝔽₂ m)) (a : 𝔽₂ n)
    (h : ∀ b ∈ B, j b + a ∈ A) (k : ℕ) :
    ∀ x ∈ k • B, j x + k • a ∈ k • A := by
  induction k with
  | zero =>
    intro x hx
    simp at hx
    simp [hx]
  | succ k ih =>
    intro x hx
    rw [succ_nsmul] at hx
    obtain ⟨y, hy, b, hb, rfl⟩ := Finset.mem_add.mp hx
    rw [succ_nsmul, succ_nsmul, map_add, add_add_add_comm]
    exact Finset.mem_add.mpr ⟨_, ih y hy, _, h b hb, rfl⟩

theorem OMA.solution : OMA.R_Green50_green_50_R1_H2_R1.H1 := by
  classical
  intro C hC hfull n A hA
  obtain ⟨a, ha⟩ := hA
  let S := A.image (fun x => x + a)
  let U := Submodule.span (ZMod 2) (S : Set (𝔽₂ n))
  let m := Module.finrank (ZMod 2) U
  let e : (𝔽₂ m) ≃ₗ[ZMod 2] U := (Module.finBasis (ZMod 2) U).equivFun.symm
  let j : 𝔽₂ m →ₗ[ZMod 2] 𝔽₂ n := U.subtype.comp e.toLinearMap
  have hj : Function.Injective j := U.injective_subtype.comp e.injective
  let B := univ.filter (fun x => j x ∈ S)
  have hB : ∀ x, x ∈ B ↔ j x ∈ S := by simp [B]
  have him : B.image j = S := by
    ext y
    constructor
    · intro hy
      obtain ⟨x,hx,rfl⟩ := mem_image.mp hy
      exact (hB x).mp hx
    · intro hy
      have hyU : y ∈ U := Submodule.subset_span hy
      obtain ⟨x,hx⟩ := e.surjective (⟨y,hyU⟩ : U)
      have hxy : j x = y := congrArg Subtype.val hx
      exact mem_image.mpr ⟨x, (hB x).mpr (hxy.symm ▸ hy), hxy⟩
  have hcard : B.card = A.card := by
    rw [← card_image_of_injective B hj, him]
    exact card_image_of_injective A (fun _ _ h => add_right_cancel h)
  have hz : 0 ∈ B := by
    rw [hB, map_zero]
    exact mem_image.mpr ⟨a,ha,cube_add_self n a⟩
  have hspan : Submodule.span (ZMod 2) (B : Set (𝔽₂ m)) = ⊤ := by
    apply Submodule.map_injective_of_injective hj
    rw [Submodule.map_span, ← Finset.coe_image, him, Submodule.map_top]
    change U = LinearMap.range (U.subtype.comp e.toLinearMap)
    rw [LinearMap.range_comp, LinearMap.range_eq_top.mpr e.surjective,
      Submodule.map_top, Submodule.range_subtype]
  obtain ⟨W,v,hsub,hsize⟩ := hfull m B hz hspan
  refine ⟨W.map j,j v,?_,?_⟩
  · have hback : ∀ b ∈ B, j b + a ∈ A := by
      intro b hb
      obtain ⟨x,hx,he⟩ := mem_image.mp ((hB b).mp hb)
      rwa [← he, add_assoc, cube_add_self, add_zero]
    have hten : (10 : ℕ) • a = 0 := by
      rw [show (10 : ℕ) = 5 * 2 by decide, mul_smul, two_smul, cube_add_self, smul_zero]
    rintro _ ⟨w, hw, rfl⟩
    obtain ⟨u, hu, rfl⟩ := Submodule.mem_map.mp hw
    have hx : v + u ∈ (10 : ℕ) • B := hsub ⟨u,hu,rfl⟩
    have ht := lift_sum j A B a hback 10 _ hx
    rw [map_add, hten, add_zero] at ht
    exact ht
  · have hmn : m ≤ n := by
      simpa [m] using U.finrank_le
    rw [show W.map j = (W.map e.toLinearMap).map U.subtype from Submodule.map_comp e.toLinearMap U.subtype W,
      Submodule.finrank_map_subtype_eq, e.finrank_map_eq, ← hcard]
    have hmul := Nat.mul_le_mul_right (n-m) (show 1 ≤ C from hC)
    rw [one_mul] at hmul
    have he : C*n = C*m + C*(n-m) := by rw [← Nat.mul_add, Nat.add_sub_of_le hmn]
    calc
      _ = 2^(n-m) * (2^m * B.card^C) := by
        rw [← mul_assoc, ← pow_add, Nat.sub_add_cancel hmn]
      _ ≤ 2^(n-m) * 2^(Module.finrank (ZMod 2) W + C*m) :=
        Nat.mul_le_mul_left _ hsize
      _ ≤ _ := by
        rw [← pow_add]
        exact Nat.pow_le_pow_right (by decide) (by omega)

