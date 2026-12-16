import Link from "next/link";
import ForgotPasswordForm from "@/components/auth/forgot-password-form";

export default function ForgotPasswordPage() {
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
            Account recovery
          </p>

          <h1 className="mb-2 text-2xl font-bold text-[#292D29]">
            Forgot your password?
          </h1>

          <p className="mb-7 text-sm leading-6 text-gray-600">
            Enter the email address associated with your Arrlot account.
            We&apos;ll send you a link to reset your password.
          </p>

          <ForgotPasswordForm />
        </section>
      </div>
    </main>
  );
}