import Link from "next/link";
import RegisterForm from "@/components/auth/register-form";

export default function RegisterPage() {
  return (
    <main className="flex min-h-screen items-center justify-center bg-[#F7F8F5] px-5 py-12">
      <div className="w-full max-w-md">
        <Link
          href="/"
          className="mb-8 block text-center text-3xl font-bold tracking-tight text-[#292D29]"
        >
          Arrlot<span className="text-[#8CA284]">.</span>
        </Link>

        <section className="rounded-2xl border border-gray-100 bg-white p-7 shadow-sm sm:p-9">
          <p className="mb-2 text-sm font-semibold uppercase tracking-wider text-[#71876A]">
            Welcome to Arrlot
          </p>

          <h1 className="mb-2 text-2xl font-bold text-[#292D29]">
            Create your account
          </h1>

          <p className="mb-7 text-sm leading-6 text-gray-600">
            One account for discovering events, managing organisations,
            connecting with communities and accessing services.
          </p>

          <RegisterForm />
        </section>

        <p className="mt-6 text-center text-xs text-gray-500">
          By creating an account, you agree to Arrlot&apos;s applicable
          terms and policies.
        </p>
      </div>
    </main>
  );
}